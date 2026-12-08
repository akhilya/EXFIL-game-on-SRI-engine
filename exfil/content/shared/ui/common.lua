local Items = require("shared.items")
local UiCfg = require("shared.config.ui")

local Common = {}

local hoverSfxCd = 0.0
local uiNow = 0.0

function Common.tick(dt)
    local step = dt or 0.016
    uiNow = uiNow + step
    hoverSfxCd = math.max(0.0, hoverSfxCd - step)
end

function Common.now()
    return uiNow
end

function Common._unusedDblClick()
    local lastKey, lastT = nil, -10.0
    return {
        check = function(self, key)
            local now = uiNow
            if key ~= nil and lastKey == key and (now - lastT) <= (UiCfg.DoubleClickWindow or 0.36) then
                lastKey = nil
                lastT = -10.0
                return true
            end
            lastKey = key
            lastT = now
            return false
        end,
        reset = function(self)
            lastKey = nil
            lastT = -10.0
        end,
    }
end

function Common.playSfx(name, vol, scope)
    local opts = { bus = "SFX", volume = vol or 0.58 }
    if scope then opts.scope = scope end
    pcall(Audio.Play2D, "game/audio/ui/" .. name, opts)
end

function Common.playHover()
    if hoverSfxCd > 0 then return end
    hoverSfxCd = UiCfg.HoverSfxCooldown
    Common.playSfx("ui_hover.wav", 0.26)
end

function Common.safeShow(doc, mode)
    if not doc then return false end
    local ok, res, err = pcall(function() return doc:Show(mode) end)
    if not ok or not res then
        Log.warning("[UI] Show failed: " .. tostring(ok and err or res))
        return false
    end
    return true
end

function Common.safeHide(doc)
    if not doc then return false end
    local ok, res = pcall(function() return doc:Hide() end)
    if not ok then
        Log.warning("[UI] Hide failed: " .. tostring(res))
        return false
    end
    return res ~= false
end

function Common.serializeItems(list)
    local out = {}
    for i, s in ipairs(list) do
        local def = Items[s.id] or {}
        out[i] = { index = i, id = s.id, count = s.count, name = def.name or s.id, rarity = def.rarity or 1 }
    end
    return out
end

function Common.iconImg(id, cls, frame)
    return '<img src="game/ui/icons/big/' .. id .. '_f' .. (frame or 0) .. '.png" class="' .. cls .. '"/>'
end

function Common.gridCellHtml(id, count, frame, price)
    local def = Items[id] or {}
    local rar = def.rarity or 1
    local cntHtml = (count and count > 1) and ('<span class="gcnt">×' .. tostring(count) .. '</span>') or ""
    local priceHtml = price and ('<span class="gprice">' .. tostring(price) .. '₽</span>') or ""
    return '<div class="grar-dot grar' .. rar .. '"></div>' .. Common.iconImg(id, "gicon", frame) .. priceHtml .. cntHtml
end

function Common.buildInfoHtml(def, itemId)
    if not def then return "" end
    local id = itemId or def.id
    if not id then
        for k, v in pairs(Items) do
            if v == def then id = k; break end
        end
    end
    local kind = UiCfg.ItemTypeLabels[def.type] or "Предмет"
    local rows = {
        '<div class="pvrow"><span>Тип</span><b>' .. kind .. '</b></div>',
        '<div class="pvrow"><span>Вес</span><b>' .. string.format("%.1f кг", def.weight or 0) .. '</b></div>',
        '<div class="pvrow"><span>Цена</span><b>' .. tostring(def.price or 0) .. ' ₽</b></div>',
    }
    if def.type == "weapon" then
        rows[#rows + 1] = '<div class="pvrow"><span>Урон / Маг</span><b>' .. tostring(def.damage or 0) .. ' / ' .. tostring(def.magSize or 0) .. '</b></div>'
        local ammoDef = def.ammoType and Items[def.ammoType] or nil
        rows[#rows + 1] = '<div class="pvrow"><span>Калибр</span><b>' .. tostring((ammoDef and ammoDef.name) or def.ammoType or "—") .. '</b></div>'
    elseif def.type == "ammo" and id then
        local compat = {}
        for wk, w in pairs(Items) do
            if type(w) == "table" and w.type == "weapon" and w.ammoType == id then
                compat[#compat + 1] = { name = w.name or wk, price = w.price or 0 }
            end
        end
        table.sort(compat, function(a, b)
            if a.price ~= b.price then return a.price < b.price end
            return tostring(a.name) < tostring(b.name)
        end)
        local names = {}
        for _, w in ipairs(compat) do names[#names + 1] = w.name end
        local listText = #names > 0 and table.concat(names, ", ") or "—"
        rows[#rows + 1] = '<div class="pvrow pvrow-compat"><span>Оружие</span><b>' .. listText .. '</b></div>'
    elseif def.type == "medical" then
        rows[#rows + 1] = '<div class="pvrow"><span>Лечение</span><b>+' .. tostring(def.heal or 0) .. ' HP</b></div>'
    elseif def.type == "armor" then
        rows[#rows + 1] = '<div class="pvrow"><span>Защита</span><b>' .. tostring(math.floor((def.absorb or 0) * 100)) .. '%</b></div>'
    end
    return table.concat(rows)
end

function Common.fillRows(doc, prefix, serialized, frame, drag, dragSrc, selectedIndex)
    if not doc then return end
    for i = 1, UiCfg.SlotCount do
        local el = doc:GetElement(prefix .. i)
        if el then
            local s = serialized[i]
            if s then
                el:SetInnerRml(Common.gridCellHtml(s.id, s.count, frame))
                el:SetClass("empty", false)
                el:SetClass("hidden", false)
                el:SetClass("selected", selectedIndex == i)
                el:SetClass("dragging", not not (drag and drag.active and drag.src == dragSrc and drag.index == i))
            else
                el:SetInnerRml("")
                el:SetClass("empty", true)
                el:SetClass("hidden", false)
                el:SetClass("selected", false)
                el:SetClass("dragging", false)
            end
        end
    end
end

function Common.fmtTime(s)
    s = math.max(0, math.floor(s))
    return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

function Common.setHint(hud, hudModel, modelKey, elementId, text)
    if hudModel then hudModel:Set(modelKey, text or "") end
    local el = hud and hud:GetElement(elementId) or nil
    if el then el:SetClass("hidden", not text or text == "") end
end

return Common
