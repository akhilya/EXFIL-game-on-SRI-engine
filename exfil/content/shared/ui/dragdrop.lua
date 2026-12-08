local Common = require("shared.ui.common")

local DragDrop = {}
DragDrop.__index = DragDrop

function DragDrop.new(ctx)
    return setmetatable({ ctx = ctx, drag = nil }, DragDrop)
end

local function dragElementId(d)
    if not d then return nil end
    if d.src == "inv" then return "inv-" .. tostring(d.index)
    elseif d.src == "stash" then return "stash-" .. tostring(d.index)
    elseif d.src == "eq" then return "eq-" .. tostring(d.slot)
    elseif d.src == "take" then return "take-" .. tostring(d.index)
    elseif d.src == "put" then return "put-" .. tostring(d.index) end
    return nil
end

function DragDrop:cancel()
    local d = self.drag
    if d then
        local doc = (d.doc == "inv") and self.ctx.inventoryDoc or self.ctx.lootDoc
        local eid = dragElementId(d)
        if doc and eid then
            local el = doc:GetElement(eid)
            if el then el:SetClass("dragging", false) end
        end
    end
    self.drag = nil
    if self.ctx.inventoryDoc then
        local g = self.ctx.inventoryDoc:GetElement("inv-drag-ghost")
        if g then g:SetClass("hidden", true); g:SetInnerRml("") end
    end
    if self.ctx.lootDoc then
        local g = self.ctx.lootDoc:GetElement("loot-drag-ghost")
        if g then g:SetClass("hidden", true); g:SetInnerRml("") end
    end
end

function DragDrop:start(docName, src, index, slot, id, ev)
    if not id then return end
    local params = ev and ev.parameters or nil
    local mx = params and tonumber(params.mouse_x) or 0
    local my = params and tonumber(params.mouse_y) or 0
    self.drag = {
        doc = docName, src = src, index = index, slot = slot, id = id,
        startX = mx, startY = my, active = false,
    }
end

function DragDrop:updateGhost(docName, ev, rotFrame, invRotFrame)
    local d = self.drag
    if not d or d.doc ~= docName then return end
    local params = ev and ev.parameters or nil
    local mx = params and tonumber(params.mouse_x)
    local my = params and tonumber(params.mouse_y)
    if not mx or not my then return end
    local doc = (docName == "inv") and self.ctx.inventoryDoc or self.ctx.lootDoc
    local ghostId = (docName == "inv") and "inv-drag-ghost" or "loot-drag-ghost"
    if not doc then return end

    if not d.active then
        if math.abs(mx - d.startX) + math.abs(my - d.startY) < 6 then return end
        d.active = true
        local eid = dragElementId(d)
        if eid then
            local el = doc:GetElement(eid)
            if el then el:SetClass("dragging", true) end
        end
        local g = doc:GetElement(ghostId)
        if g then
            local fr = (docName == "inv") and invRotFrame or rotFrame
            g:SetInnerRml(Common.iconImg(d.id, "drag-ghost-img", fr))
            g:SetClass("hidden", false)
        end
    end
    local g = doc:GetElement(ghostId)
    if g then
        g:SetProperty("left", string.format("%.0fpx", mx - 22))
        g:SetProperty("top", string.format("%.0fpx", my - 22))
    end
end

return DragDrop
