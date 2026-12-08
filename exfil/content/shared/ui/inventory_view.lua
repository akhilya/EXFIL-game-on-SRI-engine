-- Inventory and loot view
local State = require("shared.gamestate")
local Items = require("shared.items")
local UiCfg = require("shared.config.ui")
local Common = require("shared.ui.common")

local InventoryView = {}
InventoryView.__index = InventoryView

function InventoryView.new(ctx)
    return setmetatable({
        ctx = ctx,
        lootOpen = false,
        inventoryOpen = false,
        previewId = nil,
        invPreviewId = nil,
        invSelected = nil,
        lootSelected = nil,
        invDblClick = Common.makeDoubleClick(),
        lootDblClick = Common.makeDoubleClick(),
        rotT = 0,
        rotFrame = 0,
        invRotT = 0,
        invRotFrame = 0,
        glitchT = -1,
    }, InventoryView)
end

function InventoryView:stashEntries()
    local out = {}
    for id, count in pairs(State.Profile.stash or {}) do
        if count > 0 then out[#out + 1] = { id = id, count = count } end
    end
    table.sort(out, function(a, b)
        local da, db = Items[a.id] or {}, Items[b.id] or {}
        if (da.rarity or 1) ~= (db.rarity or 1) then return (da.rarity or 1) > (db.rarity or 1) end
        return (da.name or a.id) < (db.name or b.id)
    end)
    return out
end

function InventoryView:selectionData()
    local sel = self.invSelected
    if not sel then return nil end
    if sel.src == "inv" then
        local s = State.playerInventory.slots[sel.index]
        if s then return s.id, s.count, Items[s.id] or {}, sel end
    elseif sel.src == "stash" then
        local e = self:stashEntries()[sel.index]
        if e then return e.id, e.count, Items[e.id] or {}, sel end
    elseif sel.src == "eq" then
        local id = State.equipment and State.equipment[sel.slot]
        if id then return id, 1, Items[id] or {}, sel end
    end
    return nil
end

function InventoryView:lootSelectionData()
    local sel = self.lootSelected
    local c = State.openContainer and State.containers[State.openContainer]
    if not sel or not c then return nil end
    if sel.src == "take" then
        local s = c.items[sel.index]
        if s then return s.id, s.count, Items[s.id] or {}, sel end
    elseif sel.src == "put" then
        local s = State.playerInventory.slots[sel.index]
        if s then return s.id, s.count, Items[s.id] or {}, sel end
    end
    return nil
end

function InventoryView:updateLootDetails()
    local loot = self.ctx.lootDoc
    if not loot then return end
    local id, _, def, sel = self:lootSelectionData()
    local iconEl = loot:GetElement("preview-icon")
    local nameEl = loot:GetElement("preview-name")
    local infoEl = loot:GetElement("preview-info")
    local actBtn = loot:GetElement("loot-action")
    local actLbl = loot:GetElement("loot-action-label")
    if not id then
        self.previewId = nil
        if iconEl then iconEl:SetInnerRml("") end
        if nameEl then nameEl:SetInnerRml("") end
        if infoEl then infoEl:SetInnerRml("") end
        if actBtn then actBtn:SetClass("hidden", true) end
        return
    end
    if self.previewId ~= id then
        self.previewId = id
        self.rotFrame, self.rotT = 0, 0
    end
    if iconEl then iconEl:SetInnerRml('<img src="game/ui/icons/big/' .. id .. '_f' .. self.rotFrame .. '.png" class="pvicon"/>') end
    if nameEl then nameEl:SetInnerRml(def.name or id) end
    if infoEl then infoEl:SetInnerRml(Common.buildInfoHtml(def, id)) end
    if actBtn and actLbl then
        actLbl:SetInnerRml(sel.src == "take" and "[E] ВЗЯТЬ" or "[E] ПОЛОЖИТЬ")
        actBtn:SetClass("hidden", false)
    end
end

function InventoryView:refreshLoot()
    local lootModel = self.ctx.lootModel
    if not lootModel or not self.lootOpen then return end
    local c = State.openContainer and State.containers[State.openContainer]
    if not c then return end
    lootModel:Set("containerName", c.name)
    lootModel:Set("weight", string.format("%.1f", State.playerInventory:weight()))
    local drag = self.ctx.dragDrop.drag
    local takeSel = (self.lootSelected and self.lootSelected.src == "take") and self.lootSelected.index or nil
    local putSel = (self.lootSelected and self.lootSelected.src == "put") and self.lootSelected.index or nil
    Common.fillRows(self.ctx.lootDoc, "take-", Common.serializeItems(c.items), self.rotFrame, drag, "take", takeSel)
    local invSlots = {}
    for i = 1, State.playerInventory.slotCount do invSlots[i] = State.playerInventory.slots[i] end
    Common.fillRows(self.ctx.lootDoc, "put-", invSlots, self.rotFrame, drag, "put", putSel)
    self:updateLootDetails()
end

function InventoryView:selectLoot(src, index)
    self.lootSelected = { src = src, index = index }
    Common.playSfx("ui_select.wav", 0.42)
    self:refreshLoot()
end

function InventoryView:takeItem(index)
    local c = State.openContainer and State.containers[State.openContainer]
    if not c or not c.items[index] then return end
    local s = c.items[index]
    self.previewId = s.id
    local left = State.playerInventory:add(s.id, s.count)
    if s.count - left > 0 then
        Common.playSfx("ui_move.wav", 0.58)
        s.count = left
        if s.count <= 0 then table.remove(c.items, index) end
        if #c.items > 0 then
            self.lootSelected = { src = "take", index = math.min(index, #c.items) }
        else
            self.lootSelected = nil
        end
    else
        Common.playSfx("ui_error.wav", 0.55)
    end
    self:refreshLoot()
end

function InventoryView:putItem(index)
    local c = State.openContainer and State.containers[State.openContainer]
    if not c then return end
    local s = State.playerInventory:removeAt(index)
    if not s then return end
    Common.playSfx("ui_move.wav", 0.58)
    self.previewId = s.id
    local def = Items[s.id] or {}
    local remaining = s.count
    for _, cs in ipairs(c.items) do
        if cs.id == s.id and cs.count < (def.stack or 1) then
            local take = math.min(remaining, (def.stack or 1) - cs.count)
            cs.count = cs.count + take
            remaining = remaining - take
        end
    end
    if remaining > 0 then c.items[#c.items + 1] = { id = s.id, count = remaining } end
    if not State.playerInventory.slots[index] then
        self.lootSelected = nil
        for i = 1, State.playerInventory.slotCount do
            if State.playerInventory.slots[i] then self.lootSelected = { src = "put", index = i }; break end
        end
    end
    self:refreshLoot()
end

function InventoryView:lootPrimaryAction()
    local _, _, _, sel = self:lootSelectionData()
    if not sel then return end
    if sel.src == "take" then
        self:takeItem(sel.index)
    elseif sel.src == "put" then
        self:putItem(sel.index)
    end
end

function InventoryView:openLoot(containerKey)
    if self.ctx.isBlockedForItemWindows() then return end
    self:closeInventory()
    self.ctx.closeTrader()
    self.ctx.closeDeploy()
    local cont = State.containers[containerKey]
    if cont and not cont.stashBacked then
        cont.looted = true
        if cont.entity and cont.entity:IsValid() then
            pcall(function()
                local pe = cont.entity:GetComponent("ParticleEmitter")
                if pe then pe.rate = 0; pe.overrideEmission = true; cont.entity:SetComponent("ParticleEmitter", pe) end
            end)
        end
    end
    State.openContainer = containerKey
    self.lootOpen = true
    self.lootDblClick:reset()
    self.lootSelected = nil
    if cont and cont.items and #cont.items > 0 then
        self.lootSelected = { src = "take", index = 1 }
    else
        for i = 1, State.playerInventory.slotCount do
            if State.playerInventory.slots[i] then self.lootSelected = { src = "put", index = i }; break end
        end
    end
    self:refreshLoot()
    self.glitchT = 0
    if self.ctx.armActionGuard then self.ctx.armActionGuard() end
    Common.playSfx("ui_open.wav", 0.56)
    Common.safeShow(self.ctx.lootDoc, "interactive")
end

function InventoryView:closeLoot()
    if not self.lootOpen then return end
    self.ctx.dragDrop:cancel()
    self.lootDblClick:reset()
    self.lootOpen = false
    self.lootSelected = nil
    Common.playSfx("ui_close.wav", 0.52)
    local key = State.openContainer
    State.openContainer = nil
    if key then
        local c = State.containers[key]
        if c and c.stashBacked then
            local Profile = State.Profile
            Profile.stash = {}
            for _, it in ipairs(c.items) do
                if it.id and it.count > 0 then Profile.stash[it.id] = (Profile.stash[it.id] or 0) + it.count end
            end
            State.Equipment.persist(State)
        end
    end
    Common.safeHide(self.ctx.lootDoc)
end

local function setActionVisible(doc, id, visible)
    local el = doc and doc:GetElement(id) or nil
    if el then el:SetClass("hidden", not visible) end
end

function InventoryView:updateDetails()
    local doc = self.ctx.inventoryDoc
    if not doc then return end
    local id, _, def, sel = self:selectionData()
    local iconEl = doc:GetElement("inv-preview-icon")
    local nameEl = doc:GetElement("inv-preview-name")
    local infoEl = doc:GetElement("inv-preview-info")
    if not id then
        self.invPreviewId = nil
        if iconEl then iconEl:SetInnerRml("") end
        if nameEl then nameEl:SetInnerRml("") end
        if infoEl then infoEl:SetInnerRml("") end
    else
        if self.invPreviewId ~= id then
            self.invPreviewId = id
            self.invRotFrame, self.invRotT = 0, 0
        end
        if iconEl then iconEl:SetInnerRml('<img src="game/ui/icons/big/' .. id .. '_f' .. self.invRotFrame .. '.png" class="pvicon"/>') end
        if nameEl then nameEl:SetInnerRml(def.name or id) end
        if infoEl then infoEl:SetInnerRml(Common.buildInfoHtml(def, id)) end
    end
    local inHub = State.mode == "hub"
    local isWeapon = def and def.type == "weapon"
    local isArmor = def and def.type == "armor"
    local isMedical = def and def.type == "medical"
    local fromInv = sel and sel.src == "inv"
    local fromStash = sel and sel.src == "stash"
    local fromEq = sel and sel.src == "eq"
    setActionVisible(doc, "action-use", fromInv and isMedical)
    setActionVisible(doc, "action-equip-primary", (fromInv or (fromStash and inHub)) and isWeapon)
    setActionVisible(doc, "action-equip-secondary", (fromInv or (fromStash and inHub)) and isWeapon)
    setActionVisible(doc, "action-equip-armor", (fromInv or (fromStash and inHub)) and isArmor)
    setActionVisible(doc, "action-unequip", fromEq)
    setActionVisible(doc, "action-to-inventory", fromStash and inHub)
    setActionVisible(doc, "action-to-stash", fromInv and inHub)
end

function InventoryView:refreshInventory()
    local doc = self.ctx.inventoryDoc
    local model = self.ctx.inventoryModel
    if not doc or not model then return end
    model:Set("weight", string.format("%.1f", State.playerInventory:weight()))
    model:Set("money", tostring(State.Profile.money or 0))
    local drag = self.ctx.dragDrop.drag

    for i = 1, UiCfg.SlotCount do
        local row = doc:GetElement("inv-" .. i)
        if row then
            local s = State.playerInventory.slots[i]
            if s then
                row:SetInnerRml(Common.gridCellHtml(s.id, s.count, self.invRotFrame))
                row:SetClass("empty", false); row:SetClass("hidden", false)
                row:SetClass("selected", not not (self.invSelected and self.invSelected.src == "inv" and self.invSelected.index == i))
                row:SetClass("dragging", not not (drag and drag.doc == "inv" and drag.active and drag.src == "inv" and drag.index == i))
            else
                row:SetInnerRml(""); row:SetClass("empty", true); row:SetClass("hidden", false)
                row:SetClass("selected", false); row:SetClass("dragging", false)
            end
        end
    end

    local entries = self:stashEntries()
    local stashInner = doc:GetElement("stashcol-inner")
    if stashInner then stashInner:SetClass("hidden", State.mode ~= "hub") end
    for i = 1, UiCfg.SlotCount do
        local row = doc:GetElement("stash-" .. i)
        if row then
            local e = entries[i]
            if e and State.mode == "hub" then
                row:SetInnerRml(Common.gridCellHtml(e.id, e.count, self.invRotFrame))
                row:SetClass("empty", false); row:SetClass("hidden", false)
                row:SetClass("selected", not not (self.invSelected and self.invSelected.src == "stash" and self.invSelected.index == i))
                row:SetClass("dragging", not not (drag and drag.doc == "inv" and drag.active and drag.src == "stash" and drag.index == i))
            else
                row:SetInnerRml(""); row:SetClass("empty", true); row:SetClass("hidden", State.mode ~= "hub")
                row:SetClass("selected", false); row:SetClass("dragging", false)
            end
        end
    end

    for _, slot in ipairs({ "primary", "secondary", "armor" }) do
        local row = doc:GetElement("eq-" .. slot)
        if row then
            local id = State.equipment and State.equipment[slot]
            if id then
                local def = Items[id] or {}
                local mag = (slot ~= "armor" and State.weaponMags and State.weaponMags[id]) or nil
                row:SetInnerRml(
                    '<div class="eqcard-slot">' .. Common.iconImg(id, "eqcard-img", self.invRotFrame) .. '</div>' ..
                    '<div class="eqcard-info"><div class="eqcard-lbl">' .. UiCfg.SlotLabels[slot] .. '</div>' ..
                    '<div class="eqcard-val">' .. (def.name or id) .. '</div>' ..
                    (mag and ('<div class="eqcard-mag">' .. tostring(mag) .. '</div>') or '') .. '</div>'
                )
                row:SetClass("empty", false)
            else
                row:SetInnerRml(
                    '<div class="eqcard-slot empty"></div>' ..
                    '<div class="eqcard-info"><div class="eqcard-lbl">' .. UiCfg.SlotLabels[slot] .. '</div>' ..
                    '<div class="eqcard-val muted">Пусто</div></div>'
                )
                row:SetClass("empty", true)
            end
            row:SetClass("active", not not (id and State.activeWeaponSlot == slot))
            row:SetClass("selected", not not (self.invSelected and self.invSelected.src == "eq" and self.invSelected.slot == slot))
            row:SetClass("dragging", not not (drag and drag.doc == "inv" and drag.active and drag.src == "eq" and drag.slot == slot))
        end
    end
    self:updateDetails()
end

function InventoryView:openInventory()
    if self.ctx.isBlockedForItemWindows() then return end
    if self.lootOpen then self:closeLoot() end
    self.ctx.closeTrader()
    self.ctx.closeDeploy()
    self.inventoryOpen = true
    self.invDblClick:reset()
    if not self.invSelected then
        if State.equipment and State.equipment.primary then
            self.invSelected = { src = "eq", slot = "primary" }
        else
            for i = 1, State.playerInventory.slotCount do
                if State.playerInventory.slots[i] then self.invSelected = { src = "inv", index = i }; break end
            end
        end
    end
    self:refreshInventory()
    if self.ctx.armActionGuard then self.ctx.armActionGuard() end
    Common.playSfx("ui_open.wav", 0.56)
    Common.safeShow(self.ctx.inventoryDoc, "interactive")
end

function InventoryView:closeInventory()
    if not self.inventoryOpen then return end
    self.ctx.dragDrop:cancel()
    self.invDblClick:reset()
    self.inventoryOpen = false
    self.invSelected = nil
    Common.playSfx("ui_close.wav", 0.52)
    Common.safeHide(self.ctx.inventoryDoc)
end

function InventoryView:primaryAction()
    local id, _, def, sel = self:selectionData()
    if not id or not sel then return end
    local inHub = State.mode == "hub"
    if sel.src == "inv" then
        if def.type == "medical" then
            self:useMed()
        elseif def.type == "weapon" then
            local slot = (not State.equipment.primary) and "primary" or ((not State.equipment.secondary) and "secondary" or "primary")
            self:equip(slot)
        elseif def.type == "armor" then
            self:equip("armor")
        elseif inHub and State.Equipment.moveInventoryToStash(State, sel.index) then
            Common.playSfx("ui_move.wav", 0.55)
            self.invSelected = nil
            self:refreshInventory()
        end
    elseif sel.src == "stash" and inHub then
        if State.Equipment.moveStashToInventory(State, id) then
            Common.playSfx("ui_move.wav", 0.55)
            self.invSelected = nil
            self:refreshInventory()
        elseif def.type == "weapon" or def.type == "armor" then
            local slot = def.type == "armor" and "armor" or ((not State.equipment.primary) and "primary" or "secondary")
            self:equip(slot)
        end
    elseif sel.src == "eq" then
        if State.Equipment.unequip(State, sel.slot) then
            Common.playSfx("ui_equip.wav", 0.55)
            self.invSelected = nil
            self:refreshInventory()
            State.notifyUiChanged()
        else
            Common.playSfx("ui_error.wav", 0.50)
        end
    end
end

function InventoryView:select(src, index, slot)
    self.invSelected = { src = src, index = index, slot = slot }
    Common.playSfx("ui_select.wav", 0.42)
    self:refreshInventory()
end

function InventoryView:equip(slot)
    local id, _, _, sel = self:selectionData()
    if not id or not sel then return end
    local ok = false
    if sel.src == "inv" then ok = State.Equipment.equipFromInventory(State, sel.index, slot)
    elseif sel.src == "stash" and State.mode == "hub" then ok = State.Equipment.equipFromStash(State, id, slot) end
    if ok then
        Common.playSfx("ui_equip.wav", 0.60)
        self:refreshInventory()
        State.notifyUiChanged()
    else
        Common.playSfx("ui_error.wav", 0.50)
    end
end

function InventoryView:useMed()
    local id, _, def, sel = self:selectionData()
    if not id or not sel or sel.src ~= "inv" or def.type ~= "medical" then return end
    if State.medUse or State.paused or (State.medCooldown or 0) > 0 or State.health >= State.maxHealth then
        Common.playSfx("ui_error.wav", 0.48)
        return
    end
    State.medUse = { id = id, t = 0, duration = def.channelTime or 2.0, heal = def.heal or 0, lastHealth = State.health }
    Common.playSfx("ui_select.wav", 0.50)
end

function InventoryView:updateMedUse(dt)
    if not State.paused then State.medCooldown = math.max(0, (State.medCooldown or 0) - dt) end
    local mu = State.medUse
    local doc = self.ctx.inventoryDoc
    local bar = doc and doc:GetElement("useprogress") or nil
    local fill = doc and doc:GetElement("useprogress-fill") or nil
    if not mu then
        if bar then bar:SetClass("hidden", true) end
        return
    end
    if State.paused then return end
    if State.health < (mu.lastHealth or State.health) or State.playerSprinting then
        State.medUse = nil
        if bar then bar:SetClass("hidden", true) end
        return
    end
    mu.lastHealth = State.health
    if State.playerInventory:countOf(mu.id) <= 0 then State.medUse = nil; return end
    mu.t = mu.t + dt
    local frac = math.min(1, mu.t / math.max(0.1, mu.duration))
    if self.inventoryOpen and bar and fill then
        bar:SetClass("hidden", false)
        fill:SetProperty("width", string.format("%.1f%%", frac * 100))
    end
    if frac >= 1 then
        if State.playerInventory:removeAmount(mu.id, 1) then
            State.health = math.min(State.maxHealth, State.health + (mu.heal or 0))
            Common.playSfx("ui_heal.wav", 0.64)
            State.Equipment.persist(State)
        end
        State.medCooldown = 1.5
        State.medUse = nil
        if bar then bar:SetClass("hidden", true) end
        self:refreshInventory()
    end
end

function InventoryView:dropOnInventory(dstSrc, dstIndex, dstSlot)
    local dd = self.ctx.dragDrop
    local d = dd.drag
    if not d or d.doc ~= "inv" or not d.active then dd:cancel(); return end
    local changed = false
    local inHub = State.mode == "hub"
    if d.src == "inv" and dstSrc == "inv" then
        if State.playerInventory:moveOrSwap(d.index, dstIndex) then
            State.Equipment.persist(State); self.invSelected = { src = "inv", index = dstIndex }; changed = true
        end
    elseif d.src == "inv" and dstSrc == "eq" then
        if State.Equipment.equipFromInventory(State, d.index, dstSlot) then
            self.invSelected = { src = "eq", slot = dstSlot }; changed = true
        end
    elseif d.src == "eq" and dstSrc == "inv" then
        if State.Equipment.unequipToSlot(State, d.slot, dstIndex) then
            self.invSelected = { src = "inv", index = dstIndex }; changed = true
        end
    elseif d.src == "eq" and dstSrc == "eq" and d.slot ~= dstSlot then
        if (d.slot == "primary" or d.slot == "secondary") and (dstSlot == "primary" or dstSlot == "secondary") then
            if State.Equipment.swapWeaponSlots(State) then self.invSelected = { src = "eq", slot = dstSlot }; changed = true end
        end
    elseif d.src == "inv" and dstSrc == "stash" and inHub then
        if State.Equipment.moveInventoryToStash(State, d.index) then self.invSelected = nil; changed = true end
    elseif d.src == "stash" and dstSrc == "inv" and inHub then
        if State.Equipment.moveStashToInventorySlot(State, d.id, dstIndex) then
            self.invSelected = { src = "inv", index = dstIndex }; changed = true
        end
    elseif d.src == "stash" and dstSrc == "eq" and inHub then
        if State.Equipment.equipFromStash(State, d.id, dstSlot) then
            self.invSelected = { src = "eq", slot = dstSlot }; changed = true
        end
    elseif d.src == "eq" and dstSrc == "stash" and inHub then
        if State.Equipment.unequipToStash(State, d.slot) then self.invSelected = nil; changed = true end
    end
    local wasEq = (dstSrc == "eq" or d.src == "eq")
    dd:cancel()
    if changed then
        Common.playSfx(wasEq and "ui_equip.wav" or "ui_move.wav", 0.58)
        self:refreshInventory()
        State.notifyUiChanged()
    end
end

function InventoryView:tickAnimations(dt)
    local loot = self.ctx.lootDoc
    if self.glitchT >= 0 and loot then
        self.glitchT = self.glitchT + dt
        local target = loot:GetElement("lootwin")
        if target then
            local stage = math.floor(self.glitchT / 0.06)
            target:SetClass("g1", stage == 0)
            target:SetClass("g2", stage == 1)
            target:SetClass("g3", stage == 2)
            if stage > 2 then self.glitchT = -1 end
        else
            self.glitchT = -1
        end
    end
    local drag = self.ctx.dragDrop.drag
    if self.lootOpen then
        self.rotT = self.rotT + dt
        if self.rotT >= 0.14 then
            self.rotT = 0
            self.rotFrame = (self.rotFrame + 1) % 8
            self:refreshLoot()
            if self.previewId and loot then
                local el = loot:GetElement("preview-icon")
                if el then el:SetInnerRml('<img src="game/ui/icons/big/' .. self.previewId .. '_f' .. self.rotFrame .. '.png" class="pvicon"/>') end
            end
            if drag and drag.doc == "loot" and drag.active and loot then
                local g = loot:GetElement("loot-drag-ghost")
                if g then g:SetInnerRml(Common.iconImg(drag.id, "drag-ghost-img", self.rotFrame)) end
            end
        end
    end
    if self.inventoryOpen then
        self.invRotT = self.invRotT + dt
        if self.invRotT >= 0.14 then
            self.invRotT = 0
            self.invRotFrame = (self.invRotFrame + 1) % 8
            self:refreshInventory()
            if self.invPreviewId and self.ctx.inventoryDoc then
                local el = self.ctx.inventoryDoc:GetElement("inv-preview-icon")
                if el then el:SetInnerRml('<img src="game/ui/icons/big/' .. self.invPreviewId .. '_f' .. self.invRotFrame .. '.png" class="pvicon"/>') end
            end
            if drag and drag.doc == "inv" and drag.active and self.ctx.inventoryDoc then
                local g = self.ctx.inventoryDoc:GetElement("inv-drag-ghost")
                if g then g:SetInnerRml(Common.iconImg(drag.id, "drag-ghost-img", self.invRotFrame)) end
            end
        end
    end
end

function InventoryView:bindEvents()
    local loot = self.ctx.lootDoc
    local inv = self.ctx.inventoryDoc
    local dd = self.ctx.dragDrop

    loot:On("", "mousemove", function(ev) dd:updateGhost("loot", ev, self.rotFrame, self.invRotFrame) end)
    loot:On("", "mouseup", function() if dd.drag and dd.drag.doc == "loot" then dd:cancel() end end)
    loot:On("loot-close", "mousedown", function() self:closeLoot() end)
    loot:On("loot-action", "mousedown", function() self:lootPrimaryAction() end)
    loot:On("loot-action", "mouseover", Common.playHover)
    for i = 1, UiCfg.SlotCount do
        loot:On("take-" .. i, "mousedown", function(ev)
            local c = State.openContainer and State.containers[State.openContainer]
            local s = c and c.items[i]
            if s then self:selectLoot("take", i); dd:start("loot", "take", i, nil, s.id, ev) end
        end)
        loot:On("take-" .. i, "mouseup", function()
            if not dd.drag or dd.drag.doc ~= "loot" then return end
            if not dd.drag.active then
                if dd.drag.src == "take" and dd.drag.index == i and self.lootDblClick:check("take:" .. i) then
                    self:takeItem(i)
                end
            elseif dd.drag.src == "put" then
                self:putItem(dd.drag.index)
            end
            dd:cancel()
        end)
        loot:On("put-" .. i, "mousedown", function(ev)
            local s = State.playerInventory.slots[i]
            if s then self:selectLoot("put", i); dd:start("loot", "put", i, nil, s.id, ev) end
        end)
        loot:On("put-" .. i, "mouseup", function()
            if not dd.drag or dd.drag.doc ~= "loot" then return end
            if not dd.drag.active then
                if dd.drag.src == "put" and dd.drag.index == i and self.lootDblClick:check("put:" .. i) then
                    self:putItem(i)
                end
            elseif dd.drag.src == "take" then
                local c = State.openContainer and State.containers[State.openContainer]
                local cs = c and c.items[dd.drag.index]
                if cs then
                    local left = State.playerInventory:addToSlot(i, cs.id, cs.count)
                    if left > 0 then left = State.playerInventory:add(cs.id, left) end
                    if cs.count - left > 0 then
                        Audio.Play2D("game/audio/ui_click.wav")
                        cs.count = left
                        if cs.count <= 0 then table.remove(c.items, dd.drag.index) end
                        self:refreshLoot()
                    end
                end
            elseif dd.drag.src == "put" then
                if State.playerInventory:moveOrSwap(dd.drag.index, i) then
                    Audio.Play2D("game/audio/ui_click.wav")
                    self:refreshLoot()
                end
            end
            dd:cancel()
        end)
    end

    inv:On("inventory-close", "mousedown", function() self:closeInventory() end)
    inv:On("", "mousemove", function(ev) dd:updateGhost("inv", ev, self.rotFrame, self.invRotFrame) end)
    inv:On("", "mouseup", function() if dd.drag and dd.drag.doc == "inv" then dd:cancel() end end)
    for i = 1, UiCfg.SlotCount do
        inv:On("inv-" .. i, "mousedown", function(ev)
            self:select("inv", i)
            local s = State.playerInventory.slots[i]
            if s then dd:start("inv", "inv", i, nil, s.id, ev) end
        end)
        inv:On("inv-" .. i, "mouseup", function()
            if dd.drag and dd.drag.doc == "inv" and not dd.drag.active then
                dd:cancel()
                if self.invDblClick:check("inv:" .. i) then self:primaryAction() end
                return
            end
            self:dropOnInventory("inv", i, nil)
        end)
        inv:On("stash-" .. i, "mousedown", function(ev)
            self:select("stash", i)
            local e = self:stashEntries()[i]
            if e then dd:start("inv", "stash", i, nil, e.id, ev) end
        end)
        inv:On("stash-" .. i, "mouseup", function()
            if dd.drag and dd.drag.doc == "inv" and not dd.drag.active then
                dd:cancel()
                if self.invDblClick:check("stash:" .. i) then self:primaryAction() end
                return
            end
            self:dropOnInventory("stash", i, nil)
        end)
    end
    for _, slot in ipairs({ "primary", "secondary", "armor" }) do
        inv:On("eq-" .. slot, "mousedown", function(ev)
            self:select("eq", nil, slot)
            local id = State.equipment and State.equipment[slot]
            if id then dd:start("inv", "eq", nil, slot, id, ev) end
        end)
        inv:On("eq-" .. slot, "mouseup", function()
            if dd.drag and dd.drag.doc == "inv" and not dd.drag.active then
                dd:cancel()
                if self.invDblClick:check("eq:" .. slot) then self:primaryAction() end
                return
            end
            self:dropOnInventory("eq", nil, slot)
        end)
    end
    inv:On("action-use", "mousedown", function() self:useMed() end)
    inv:On("action-equip-primary", "mousedown", function() self:equip("primary") end)
    inv:On("action-equip-secondary", "mousedown", function() self:equip("secondary") end)
    inv:On("action-equip-armor", "mousedown", function() self:equip("armor") end)
    inv:On("action-unequip", "mousedown", function()
        local _, _, _, sel = self:selectionData()
        if sel and sel.src == "eq" and State.Equipment.unequip(State, sel.slot) then
            Common.playSfx("ui_equip.wav", 0.55)
            self.invSelected = nil
            self:refreshInventory()
        end
    end)
    inv:On("action-to-inventory", "mousedown", function()
        local id, _, _, sel = self:selectionData()
        if id and sel and sel.src == "stash" and State.Equipment.moveStashToInventory(State, id) then
            Common.playSfx("ui_move.wav", 0.55)
            self.invSelected = nil
            self:refreshInventory()
        end
    end)
    inv:On("action-to-stash", "mousedown", function()
        local _, _, _, sel = self:selectionData()
        if sel and sel.src == "inv" and State.Equipment.moveInventoryToStash(State, sel.index) then
            Common.playSfx("ui_move.wav", 0.55)
            self.invSelected = nil
            self:refreshInventory()
        end
    end)
    for _, id in ipairs({ "action-use", "action-equip-primary", "action-equip-secondary", "action-equip-armor", "action-unequip", "action-to-inventory", "action-to-stash" }) do
        inv:On(id, "mouseover", Common.playHover)
    end
end

return InventoryView
