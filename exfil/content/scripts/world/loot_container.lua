-- Properties.containerType: supply_crate | weapon_crate | med_cabinet | stash_hidden
Properties = {
    containerType = "supply_crate",
    displayName = "Ящик снабжения",
}

local Loot = require("shared.loot_tables")
local State = require("shared.gamestate")

function OnStart()
    local items = Loot.roll(Properties.containerType)
    State.registerContainer(tostring(entity:GetId()), {
        items = items,
        type = Properties.containerType,
        name = Properties.displayName,
        entity = entity,
    })
    Log.info("container ready: " .. Properties.displayName .. " items=" .. #items)
end

function OnDestroy()
    State.containers[tostring(entity:GetId())] = nil
end
