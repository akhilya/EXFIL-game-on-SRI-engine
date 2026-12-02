local Enemies = {}

Enemies.Factions = {
    scavs = { id = "scavs", name = "Дикие", cssClass = "fac-scavs", tracer = { 2.0, 1.35, 0.35 } },
    raiders = { id = "raiders", name = "Синдикат", cssClass = "fac-raiders", tracer = { 2.4, 0.52, 0.28 } },
}

local function jitter(lo, hi)
    return lo + math.random() * (hi - lo)
end

local Archetypes = {
    scav = {
        displayName = "Скав",
        faction = "scavs",
        hp = 80,
        damage = 10,
        projectileSpeed = 125,
        spreadDeg = 3.0,
        burstMin = 2, burstMax = 3,
        shotInterval = 0.21,
        cooldownMin = 0.85, cooldownMax = 1.45,
        sightRange = 52, sightFovDeg = 120, engageRange = 46,
        preferredMin = 14, preferredMax = 34,
        reactionMin = 0.35, reactionMax = 0.65,
        lossTime = 6.5,
        walkSpeed = 1.6, runSpeed = 4.0,
        repositionMin = 1.8, repositionMax = 3.3, repositionDist = 4.2,
        fireWhileMoving = false,
        suppressTime = 0.0,
        stagger = 0.24,
        noiseRadius = 30,
        scale = 1.0,
        tracer = { 1.8, 1.15, 0.35 },
    },
    raider = {
        displayName = "Рейдер",
        faction = "raiders",
        hp = 115,
        damage = 12,
        projectileSpeed = 165,
        spreadDeg = 2.0,
        burstMin = 3, burstMax = 5,
        shotInterval = 0.14,
        cooldownMin = 0.75, cooldownMax = 1.30,
        sightRange = 64, sightFovDeg = 94, engageRange = 56,
        preferredMin = 18, preferredMax = 44,
        reactionMin = 0.22, reactionMax = 0.45,
        lossTime = 7.5,
        walkSpeed = 1.8, runSpeed = 4.5,
        repositionMin = 1.5, repositionMax = 2.6, repositionDist = 5.0,
        fireWhileMoving = true,
        suppressTime = 1.4,
        stagger = 0.18,
        noiseRadius = 36,
        scale = 1.0,
        tracer = { 2.2, 0.62, 0.32 },
    },
    storm = {
        displayName = "Штурмовик",
        faction = "raiders",
        hp = 145,
        damage = 5.5,
        pellets = 6,
        projectileSpeed = 125,
        spreadDeg = 5.0,
        burstMin = 1, burstMax = 2,
        shotInterval = 0.58,
        cooldownMin = 0.95, cooldownMax = 1.50,
        sightRange = 78, sightFovDeg = 90, engageRange = 38,
        preferredMin = 6, preferredMax = 20,
        reactionMin = 0.25, reactionMax = 0.50,
        lossTime = 6.5,
        walkSpeed = 1.8, runSpeed = 4.9,
        repositionMin = 1.2, repositionMax = 2.0, repositionDist = 3.4,
        fireWhileMoving = true,
        suppressTime = 0.0,
        stagger = 0.12,
        noiseRadius = 34,
        scale = 1.08,
        tracer = { 2.4, 1.0, 0.25 },
    },
    marksman = {
        displayName = "Стрелок",
        faction = "scavs",
        hp = 95,
        damage = 22,
        projectileSpeed = 245,
        spreadDeg = 1.0,
        burstMin = 1, burstMax = 2,
        shotInterval = 0.85,
        cooldownMin = 1.15, cooldownMax = 1.85,
        sightRange = 78, sightFovDeg = 80, engageRange = 72,
        preferredMin = 30, preferredMax = 58,
        reactionMin = 0.32, reactionMax = 0.60,
        lossTime = 8.0,
        walkSpeed = 1.6, runSpeed = 4.1,
        repositionMin = 2.2, repositionMax = 3.6, repositionDist = 5.4,
        fireWhileMoving = false,
        suppressTime = 1.0,
        stagger = 0.22,
        noiseRadius = 38,
        scale = 0.98,
        tracer = { 0.8, 1.5, 2.4 },
    },
}

local function shallowCopy(t)
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
end

function Enemies.config(archetype, difficulty, randomize, factionOverride)
    local base = Archetypes[archetype] or Archetypes.scav
    local c = shallowCopy(base)
    c.archetype = Archetypes[archetype] and archetype or "scav"
    local d = math.max(1, math.min(3, tonumber(difficulty) or 1))
    c.difficulty = d
    if d > 1 then
        local f = d - 1
        c.hp = math.floor(c.hp * (1 + 0.16 * f) + 0.5)
        c.damage = c.damage * (1 + 0.12 * f)
        c.spreadDeg = math.max(0.6, c.spreadDeg * (1 - 0.10 * f))
        c.reactionMin = math.max(0.15, c.reactionMin * (1 - 0.10 * f))
        c.reactionMax = math.max(c.reactionMin, c.reactionMax * (1 - 0.10 * f))
    end
    if randomize ~= false then
        local scaleFactor = jitter(0.92, 1.08)
        c.scale = c.scale * scaleFactor
        local hpFactor = (0.5 + 0.5 * scaleFactor) * jitter(0.90, 1.10)
        c.hp = math.max(20, math.floor(c.hp * hpFactor + 0.5))
        c.damage = c.damage * jitter(0.85, 1.15)
        c.walkSpeed = c.walkSpeed * jitter(0.88, 1.12)
        c.runSpeed = c.runSpeed * jitter(0.88, 1.12)
        local rof = jitter(0.85, 1.15)
        c.shotInterval = c.shotInterval * rof
        c.cooldownMin = c.cooldownMin * rof
        c.cooldownMax = c.cooldownMax * rof
        c.spreadDeg = math.max(0.7, c.spreadDeg * jitter(0.85, 1.15))
        local react = jitter(0.88, 1.12)
        c.reactionMin = c.reactionMin * react
        c.reactionMax = math.max(c.reactionMin, c.reactionMax * react)
        c.sightRange = c.sightRange * jitter(0.90, 1.10)
        c.projectileSpeed = c.projectileSpeed * jitter(0.92, 1.08)
    end
    if type(factionOverride) == "string" and factionOverride ~= "" and Enemies.Factions[factionOverride] then
        c.faction = factionOverride
    end
    local fdef = Enemies.Factions[c.faction] or Enemies.Factions.scavs
    c.faction = fdef.id
    c.factionName = fdef.name
    return c
end

function Enemies.exists(archetype)
    return Archetypes[archetype] ~= nil
end

local function maybe(out, id, chance, minCount, maxCount)
    if math.random() < chance then
        out[#out + 1] = { id = id, count = math.random(minCount, maxCount) }
    end
end

function Enemies.rollCorpseLoot(archetype, difficulty)
    local out = {}
    local d = tonumber(difficulty) or 1
    local bonus = 0.06 * (d - 1)
    if archetype == "raider" then
        maybe(out, "ammo_545", 0.72, 5, 11)
        maybe(out, "dogtag", 0.45, 1, 1)
        maybe(out, "ak", 0.10 + bonus, 1, 1)
        maybe(out, "carbine", 0.10 + bonus, 1, 1)
        maybe(out, "tourniquet", 0.35, 1, 1)
        maybe(out, "ai2", 0.22, 1, 1)
        maybe(out, "armor_light", 0.10 + bonus, 1, 1)
        maybe(out, "gas_filter", 0.14, 1, 1)
        maybe(out, "usb_drive", 0.10 + bonus, 1, 1)
        maybe(out, "val_watch", 0.10, 1, 1)
    elseif archetype == "storm" then
        maybe(out, "ammo_12k", 0.72, 2, 5)
        maybe(out, "dogtag", 0.45, 1, 1)
        maybe(out, "shotgun", 0.14 + bonus, 1, 1)
        maybe(out, "ai2", 0.24, 1, 1)
        maybe(out, "medkit", 0.12, 1, 1)
        maybe(out, "armor_kevlar", 0.12 + bonus, 1, 1)
        maybe(out, "energy_drink", 0.25, 1, 1)
    elseif archetype == "marksman" then
        maybe(out, "ammo_545", 0.72, 4, 9)
        maybe(out, "dogtag", 0.40, 1, 1)
        maybe(out, "carbine", 0.16 + bonus, 1, 1)
        maybe(out, "compass", 0.22, 1, 1)
        maybe(out, "binoculars", 0.16 + bonus, 1, 1)
        maybe(out, "val_docs", 0.14 + bonus, 1, 1)
        maybe(out, "painkillers", 0.25, 1, 1)
    else
        maybe(out, "ammo_918", 0.65, 5, 10)
        maybe(out, "ammo_545", 0.20, 4, 7)
        maybe(out, "pm", 0.10, 1, 1)
        maybe(out, "smg", 0.08, 1, 1)
        maybe(out, "bandage", 0.28, 1, 1)
        maybe(out, "matches", 0.28, 1, 2)
        maybe(out, "cigarettes", 0.24, 1, 1)
        maybe(out, "bolts", 0.22, 1, 2)
        maybe(out, "duct_tape", 0.18, 1, 1)
        maybe(out, "water_flask", 0.20, 1, 1)
        maybe(out, "val_food", 0.18, 1, 1)
    end
    return out
end

return Enemies
