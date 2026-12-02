local Tables = {
    supply_crate = {
        rolls = {2, 4},
        pool = {
            { id = "ammo_918", weight = 20, min = 10, max = 22 },
            { id = "ammo_545", weight = 18, min = 10, max = 22 },
            { id = "ammo_12k", weight = 10, min = 4,  max = 8 },
            { id = "bandage", weight = 16, min = 1, max = 2 },
            { id = "tourniquet", weight = 12, min = 1, max = 2 },
            { id = "water_flask", weight = 14, min = 1, max = 1 },
            { id = "val_food", weight = 18, min = 1, max = 2 },
            { id = "val_vodka", weight = 8, min = 1, max = 1 },
            { id = "bolts", weight = 16, min = 1, max = 3 },
            { id = "duct_tape", weight = 14, min = 1, max = 2 },
            { id = "batteries", weight = 12, min = 1, max = 2 },
            { id = "spark_plug", weight = 8, min = 1, max = 1 },
            { id = "wrench", weight = 8, min = 1, max = 1 },
            { id = "copper_wire", weight = 12, min = 1, max = 2 },
            { id = "matches", weight = 14, min = 1, max = 2 },
            { id = "cigarettes", weight = 12, min = 1, max = 2 },
            { id = "gas_filter", weight = 7, min = 1, max = 1 },
        },
    },
    ammo_crate = {
        rolls = {2, 3},
        pool = {
            { id = "ammo_545", weight = 36, min = 16, max = 32 },
            { id = "ammo_918", weight = 34, min = 16, max = 32 },
            { id = "ammo_12k", weight = 22, min = 6,  max = 12 },
            { id = "bolts", weight = 6, min = 1, max = 2 },
            { id = "copper_wire", weight = 6, min = 1, max = 2 },
        },
    },
    weapon_crate = {
        rolls = {1, 2},
        pool = {
            { id = "pm", weight = 32, min = 1, max = 1 },
            { id = "smg", weight = 22, min = 1, max = 1 },
            { id = "shotgun", weight = 18, min = 1, max = 1 },
            { id = "carbine", weight = 14, min = 1, max = 1 },
            { id = "ak", weight = 10, min = 1, max = 1 },
            { id = "armor_kevlar", weight = 8, min = 1, max = 1 },
            { id = "ammo_918", weight = 24, min = 12, max = 24 },
            { id = "ammo_545", weight = 18, min = 12, max = 24 },
            { id = "ammo_12k", weight = 14, min = 4, max = 8 },
            { id = "binoculars", weight = 8, min = 1, max = 1 },
        },
    },
    med_cabinet = {
        rolls = {2, 3},
        pool = {
            { id = "bandage", weight = 32, min = 1, max = 2 },
            { id = "tourniquet", weight = 24, min = 1, max = 2 },
            { id = "painkillers", weight = 24, min = 1, max = 2 },
            { id = "ai2", weight = 20, min = 1, max = 1 },
            { id = "medkit", weight = 14, min = 1, max = 1 },
            { id = "morphine", weight = 8, min = 1, max = 1 },
            { id = "energy_drink", weight = 14, min = 1, max = 1 },
            { id = "val_meds", weight = 18, min = 1, max = 2 },
        },
    },
    stash_hidden = {
        rolls = {2, 3},
        pool = {
            { id = "val_chain", weight = 12, min = 1, max = 1 },
            { id = "val_electronics", weight = 10, min = 1, max = 1 },
            { id = "val_watch", weight = 16, min = 1, max = 1 },
            { id = "val_docs", weight = 16, min = 1, max = 1 },
            { id = "usb_drive", weight = 14, min = 1, max = 1 },
            { id = "compass", weight = 14, min = 1, max = 1 },
            { id = "binoculars", weight = 12, min = 1, max = 1 },
            { id = "keycard", weight = 6, min = 1, max = 1 },
            { id = "morphine", weight = 10, min = 1, max = 1 },
            { id = "dogtag", weight = 12, min = 1, max = 2 },
            { id = "gas_filter", weight = 10, min = 1, max = 1 },
        },
    },
}

local Loot = {}

local function rollPool(pool)
    local total = 0
    for _, e in ipairs(pool) do total = total + e.weight end
    local r = math.random() * total
    for _, e in ipairs(pool) do
        r = r - e.weight
        if r <= 0 then return e end
    end
    return pool[#pool]
end

function Loot.roll(containerType)
    local t = Tables[containerType] or Tables.supply_crate
    local n = math.random(t.rolls[1], t.rolls[2])
    local out = {}
    for _ = 1, n do
        local e = rollPool(t.pool)
        out[#out + 1] = { id = e.id, count = math.random(e.min, e.max) }
    end
    if containerType == "weapon_crate" then
        local hasAmmo = false
        local weaponAmmo = nil
        local wmap = { pm = "ammo_918", smg = "ammo_918", ak = "ammo_545", carbine = "ammo_545", shotgun = "ammo_12k" }
        for _, it in ipairs(out) do
            if it.id:sub(1, 5) == "ammo_" then hasAmmo = true end
            if wmap[it.id] then weaponAmmo = wmap[it.id] end
        end
        if not hasAmmo then
            out[#out + 1] = { id = weaponAmmo or "ammo_545", count = math.random(14, 26) }
        end
    end
    return out
end

return Loot
