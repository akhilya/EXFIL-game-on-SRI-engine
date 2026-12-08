-- Trader view
local State = require("shared.gamestate")
local Items = require("shared.items")
local Maps = require("shared.maps")
local TraderCfg = require("shared.config.trader")
local UiCfg = require("shared.config.ui")
local Common = require("shared.ui.common")

local TraderView = {}
TraderView.__index = TraderView

function TraderView.new(ctx)
    return setmetatable({
        ctx = ctx,
        traderMode = "gunsmith",
        traderOpen = false,
        traderSelected = nil,
        traderPreviewId = nil,
        dblClick = Common.makeDoubleClick(),
        deployOpen = false,
        deployMaps = {},
        rotT = 0,
        rotFrame = 0,
    }, TraderView)
end

function TraderView:activeStock()
    return self.traderMode == "vending" and TraderCfg.VendingStock or TraderCfg.GunsmithStock
end

function TraderView:sellList()
    local out = {}
    for i = 1, State.playerInventory.slotCount do
        local s = State.playerInventory.slots[i]
        if s and s.id and s.count > 0 then out[#out + 1] = { src = "inv", index = i, id = s.id, count = s.count } end
    end
    for id, count in pairs(State.Profile.stash) do
        if count > 0 then out[#out + 1] = { src = "stash", id = id, count = count } end
    end
    return out
end

function TraderView:selectionData()
    local sel = self.traderSelected
    if not sel then return nil end
    if sel.src == "buy" then
        local st = self:activeStock()[sel.index]
        if not st then return nil end
        local def = Items[st.id] or {}
        return st.id, st.count or 1, def, (def.price or 0) * (st.count or 1), sel
    elseif sel.src == "sell" then
        local e = self:sellList()[sel.index]
        if not e then return nil end
        local def = Items[e.id] or {}
        return e.id, e.count or 1, def, math.floor((def.price or 0) * TraderCfg.SellMultiplier * (e.count or 1)), sel
    end
    return nil
end

function TraderView:updateDetails()
    local doc = self.ctx.traderDoc
    if not doc then return end
    local id, count, def, totalPrice, sel = self:selectionData()
    local iconEl = doc:GetElement("trader-preview-icon")
    local nameEl = doc:GetElement("trader-preview-name")
    local infoEl = doc:GetElement("trader-preview-info")
    local buyBtn = doc:GetElement("trader-action-buy")
    local sellBtn = doc:GetElement("trader-action-sell")
    local buyLbl = doc:GetElement("trader-buy-label")
    local sellLbl = doc:GetElement("trader-sell-label")

    if not id then
        self.traderPreviewId = nil
        if iconEl then iconEl:SetInnerRml("") end
        if nameEl then nameEl:SetInnerRml("") end
        if infoEl then infoEl:SetInnerRml("") end
        if buyBtn then buyBtn:SetClass("hidden", true) end
        if sellBtn then sellBtn:SetClass("hidden", true) end
        return
    end
    if self.traderPreviewId ~= id then
        self.traderPreviewId = id
        self.rotFrame, self.rotT = 0, 0
    end
    if iconEl then iconEl:SetInnerRml('<img src="game/ui/icons/big/' .. id .. '_f' .. self.rotFrame .. '.png" class="pvicon"/>') end
    if nameEl then
        local title = def.name or id
        if count > 1 then title = title .. " ×" .. tostring(count) end
        nameEl:SetInnerRml(title)
    end
    if infoEl then
        local extra = sel.src == "buy"
            and ('<div class="pvrow"><span>Итого</span><b>' .. tostring(totalPrice) .. ' ₽</b></div>')
            or ('<div class="pvrow"><span>Выручка</span><b>+' .. tostring(totalPrice) .. ' ₽</b></div>')
        infoEl:SetInnerRml(Common.buildInfoHtml(def, id) .. extra)
    end
    if sel.src == "buy" then
        local canAfford = (State.Profile.money or 0) >= totalPrice
        if buyLbl then buyLbl:SetInnerRml(canAfford and ("[E] КУПИТЬ (" .. tostring(totalPrice) .. " ₽)") or ("МАЛО ДЕНЕГ (" .. tostring(totalPrice) .. " ₽)")) end
        if buyBtn then buyBtn:SetClass("hidden", false); buyBtn:SetClass("disabled", not canAfford) end
        if sellBtn then sellBtn:SetClass("hidden", true) end
    else
        local canSell = totalPrice > 0
        if sellLbl then sellLbl:SetInnerRml("[E] ПРОДАТЬ (+" .. tostring(totalPrice) .. " ₽)") end
        if sellBtn then sellBtn:SetClass("hidden", false); sellBtn:SetClass("disabled", not canSell) end
        if buyBtn then buyBtn:SetClass("hidden", true) end
    end
end

function TraderView:refreshTrader()
    local model = self.ctx.traderModel
    local doc = self.ctx.traderDoc
    if not model or not doc then return end
    model:Set("money", tostring(State.Profile.money))
    model:Set("shopTitle", self.traderMode == "vending" and "ТОРГОВЫЙ АВТОМАТ" or "ОРУЖЕЙНИК")
    local stock = self:activeStock()
    for i = 1, 12 do
        local row = doc:GetElement("buy-" .. i)
        if row then
            local st = stock[i]
            if st then
                local def = Items[st.id] or {}
                row:SetInnerRml(Common.gridCellHtml(st.id, st.count, self.rotFrame, (def.price or 0) * st.count))
                row:SetClass("empty", false); row:SetClass("hidden", false)
                row:SetClass("selected", not not (self.traderSelected and self.traderSelected.src == "buy" and self.traderSelected.index == i))
            else
                row:SetInnerRml(""); row:SetClass("empty", true); row:SetClass("hidden", false); row:SetClass("selected", false)
            end
        end
    end
    local list = self:sellList()
    for i = 1, UiCfg.SlotCount do
        local row = doc:GetElement("sell-" .. i)
        if row then
            local e = list[i]
            if e then
                local def = Items[e.id] or {}
                local price = math.floor((def.price or 0) * TraderCfg.SellMultiplier * e.count)
                row:SetInnerRml(Common.gridCellHtml(e.id, e.count, self.rotFrame, price))
                row:SetClass("empty", false); row:SetClass("hidden", false)
                row:SetClass("selected", not not (self.traderSelected and self.traderSelected.src == "sell" and self.traderSelected.index == i))
            else
                row:SetInnerRml(""); row:SetClass("empty", true); row:SetClass("hidden", false); row:SetClass("selected", false)
            end
        end
    end
    self:updateDetails()
end

function TraderView:primaryAction()
    local sel = self.traderSelected
    if not sel then return end
    if sel.src == "buy" then
        self:buyItem(sel.index)
    elseif sel.src == "sell" then
        self:sellItem(sel.index)
    end
end

function TraderView:selectTrader(src, index)
    if src == "buy" and not self:activeStock()[index] then return end
    if src == "sell" and not self:sellList()[index] then return end
    if src ~= "buy" and src ~= "sell" then return end
    self.traderSelected = { src = src, index = index }
    if self.dblClick:check(src .. ":" .. index) then
        self:primaryAction()
        return
    end
    Common.playSfx("ui_select.wav", 0.45)
    self:refreshTrader()
end

function TraderView:sellItem(n)
    local e = self:sellList()[n]
    if not e then return end
    local def = Items[e.id] or {}
    local gain = math.floor((def.price or 0) * TraderCfg.SellMultiplier * e.count)
    if gain <= 0 then return end
    Audio.Play2D("game/audio/buy.wav")
    if e.src == "inv" then State.playerInventory:removeAt(e.index, e.count)
    else State.Profile.stash[e.id] = nil end
    State.Profile.money = State.Profile.money + gain
    State.Equipment.persist(State)
    local listAfter = self:sellList()
    if self.traderSelected and self.traderSelected.src == "sell" then
        self.traderSelected = #listAfter > 0 and { src = "sell", index = math.min(n, #listAfter) }
            or (self:activeStock()[1] and { src = "buy", index = 1 } or nil)
    end
    self:refreshTrader()
    State.notifyUiChanged()
end

function TraderView:buyItem(n)
    local st = self:activeStock()[n]
    if not st then return end
    local def = Items[st.id] or {}
    local price = (def.price or 0) * st.count
    if State.Profile.money < price then
        Common.playSfx("ui_error.wav", 0.62)
        return
    end
    Audio.Play2D("game/audio/buy.wav")
    local left = State.playerInventory:add(st.id, st.count)
    if left == st.count then State.Profile.addItem(st.id, st.count)
    elseif left > 0 then State.Profile.addItem(st.id, left) end
    State.Profile.money = State.Profile.money - price
    State.Equipment.persist(State)
    self:refreshTrader()
    State.notifyUiChanged()
end

function TraderView:openTrader(mode)
    self.ctx.closeInventory()
    self:closeDeploy()
    self.ctx.closeLoot()
    self.traderMode = (mode == "vending") and "vending" or "gunsmith"
    self.traderOpen = true
    self.dblClick:reset()
    self.traderSelected = self:activeStock()[1] and { src = "buy", index = 1 } or nil
    self.traderPreviewId = nil
    self:refreshTrader()
    if self.ctx.armActionGuard then self.ctx.armActionGuard() end
    Common.playSfx("ui_open.wav", 0.56)
    Common.safeShow(self.ctx.traderDoc, "interactive")
end

function TraderView:closeTrader()
    if not self.traderOpen then return end
    self.dblClick:reset()
    self.traderOpen = false
    self.traderSelected, self.traderPreviewId = nil, nil
    Common.playSfx("ui_close.wav", 0.52)
    Common.safeHide(self.ctx.traderDoc)
end

function TraderView:refreshDeploy()
    local doc = self.ctx.deployDoc
    if not doc then return end
    self.deployMaps = {}
    for _, m in pairs(Maps) do self.deployMaps[#self.deployMaps + 1] = m end
    table.sort(self.deployMaps, function(a, b) return a.name < b.name end)
    for i = 1, 4 do
        local row = doc:GetElement("map-" .. i)
        local m = self.deployMaps[i]
        if row and m then
            row:SetClass("hidden", false)
            row:SetInnerRml('<div class="maprow-head"><span class="mptr">&gt;</span><span>' .. m.name .. '</span></div><div class="mapmeta">ВЫХОДОВ: ' .. #m.extracts .. ' / РЕЙД: ' .. m.raidMinutes .. ' МИН</div>')
        elseif row then
            row:SetClass("hidden", true)
        end
    end
end

function TraderView:deployToMap(n)
    local m = self.deployMaps[n]
    if not m then return end
    self.deployOpen = false
    Common.safeHide(self.ctx.deployDoc)
    Common.playSfx("deploy_horn.wav", 0.66, "session")
    self.ctx.startTransition(m.scene, function()
        State.resetRaid()
        if State.Equipment and State.Equipment.ensureCombatLoadout then
            State.Equipment.ensureCombatLoadout(State)
        end
    end)
end

function TraderView:openDeploy()
    self.ctx.closeInventory()
    self:closeTrader()
    self.ctx.closeLoot()
    self.deployOpen = true
    self:refreshDeploy()
    Common.playSfx("ui_open.wav", 0.56)
    Common.safeShow(self.ctx.deployDoc, "interactive")
end

function TraderView:closeDeploy()
    if not self.deployOpen then return end
    self.deployOpen = false
    Common.playSfx("ui_close.wav", 0.52)
    Common.safeHide(self.ctx.deployDoc)
end

function TraderView:tickAnimations(dt)
    if not self.traderOpen then return end
    self.rotT = self.rotT + dt
    if self.rotT >= 0.14 then
        self.rotT = 0
        self.rotFrame = (self.rotFrame + 1) % 8
        self:refreshTrader()
    end
end

function TraderView:bindEvents()
    local traderDoc = self.ctx.traderDoc
    local deployDoc = self.ctx.deployDoc
    for i = 1, 12 do traderDoc:On("buy-" .. i, "mousedown", function() self:selectTrader("buy", i) end) end
    for i = 1, UiCfg.SlotCount do traderDoc:On("sell-" .. i, "mousedown", function() self:selectTrader("sell", i) end) end
    traderDoc:On("trader-action-buy", "mousedown", function()
        if self.traderSelected and self.traderSelected.src == "buy" then self:buyItem(self.traderSelected.index) end
    end)
    traderDoc:On("trader-action-sell", "mousedown", function()
        if self.traderSelected and self.traderSelected.src == "sell" then self:sellItem(self.traderSelected.index) end
    end)
    traderDoc:On("trader-close", "mousedown", function() self:closeTrader() end)
    for _, id in ipairs({ "trader-action-buy", "trader-action-sell" }) do traderDoc:On(id, "mouseover", Common.playHover) end
    for i = 1, 4 do
        deployDoc:On("map-" .. i, "mousedown", function() self:deployToMap(i) end)
        deployDoc:On("map-" .. i, "mouseover", Common.playHover)
    end
    deployDoc:On("deploy-close", "mousedown", function() self:closeDeploy() end)
end

return TraderView
