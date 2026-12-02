local Profile = {
    money = 1500,
    stash = {},
    backpack = {},
    equipment = { primary = "pm", secondary = nil, armor = nil },
    activeWeaponSlot = "primary",
    weaponMags = { pm = 12 },
    settings = { sensitivity = 1.0, fov = 1.0, volume = 1.0, musicVolume = 1.0, sfxVolume = 1.0 },
    loaded = false,
}

local SLOT = "profile"

local function hasSaveApi()
    return type(SaveGame) == "table"
        and type(SaveGame.ReadData) == "function"
        and type(SaveGame.WriteData) == "function"
end

local function resetMutable()
    Profile.stash = {}
    Profile.backpack = {}
    Profile.equipment = { primary = nil, secondary = nil, armor = nil }
    Profile.activeWeaponSlot = "primary"
    Profile.weaponMags = {}
end

function Profile.serialize()
    local lines = { "money=" .. tostring(Profile.money) }
    if Profile.akGranted then lines[#lines + 1] = "akgranted=1" end
    local st = Profile.settings or {}
    lines[#lines + 1] = string.format(
        "settings=%.3f:%.3f:%.3f:%.3f:%.3f",
        st.sensitivity or 1, st.fov or 1, st.volume or 1, st.musicVolume or 1, st.sfxVolume or 1
    )
    lines[#lines + 1] = "activeWeapon=" .. tostring(Profile.activeWeaponSlot or "primary")
    for slot, id in pairs(Profile.equipment or {}) do
        if id then lines[#lines + 1] = "equip=" .. slot .. ":" .. id end
    end
    for id, count in pairs(Profile.weaponMags or {}) do
        lines[#lines + 1] = "mag=" .. id .. ":" .. tostring(count)
    end
    for id, count in pairs(Profile.backpack or {}) do
        lines[#lines + 1] = "inv=" .. id .. ":" .. tostring(count)
    end
    for id, count in pairs(Profile.stash) do
        lines[#lines + 1] = "item=" .. id .. ":" .. tostring(count)
    end
    return table.concat(lines, "\n")
end

function Profile.deserialize(data)
    resetMutable()
    if not data or data == "" then return false end
    for line in string.gmatch(data, "[^\n]+") do
        local money = string.match(line, "^money=(%d+)$")
        local id, count = string.match(line, "^item=([%w_]+):(%d+)$")
        local bid, bcount = string.match(line, "^inv=([%w_]+):(%d+)$")
        local slot, eid = string.match(line, "^equip=([%w_]+):([%w_]+)$")
        local mid, mcount = string.match(line, "^mag=([%w_]+):(%d+)$")
        local active = string.match(line, "^activeWeapon=([%w_]+)$")
        local sens5, fov5, vol5, mvol5, svol5 = string.match(line, "^settings=([%d%.]+):([%d%.]+):([%d%.]+):([%d%.]+):([%d%.]+)$")
        local sens, fov, vol = string.match(line, "^settings=([%d%.]+):([%d%.]+):([%d%.]+)$")
        if string.match(line, "^akgranted=1$") then Profile.akGranted = true end
        if money then
            Profile.money = tonumber(money)
        elseif sens5 then
            Profile.settings.sensitivity = tonumber(sens5) or 1
            Profile.settings.fov = tonumber(fov5) or 1
            Profile.settings.volume = tonumber(vol5) or 1
            Profile.settings.musicVolume = tonumber(mvol5) or 1
            Profile.settings.sfxVolume = tonumber(svol5) or 1
        elseif sens then
            Profile.settings.sensitivity = tonumber(sens) or 1
            Profile.settings.fov = tonumber(fov) or 1
            Profile.settings.volume = tonumber(vol) or 1
            Profile.settings.musicVolume = 1.0
            Profile.settings.sfxVolume = 1.0
        elseif slot then
            Profile.equipment[slot] = eid
        elseif mid then
            Profile.weaponMags[mid] = tonumber(mcount) or 0
        elseif bid then
            Profile.backpack[bid] = tonumber(bcount)
        elseif active then
            Profile.activeWeaponSlot = active
        elseif id then
            Profile.stash[id] = tonumber(count)
        end
    end
    return true
end

local function installNewGameDefaults()
    Profile.equipment.primary = "pm"
    Profile.activeWeaponSlot = "primary"
    Profile.weaponMags.pm = 12
    Profile.backpack.ammo_918 = 24
end

function Profile.load()
    if not hasSaveApi() then
        resetMutable()
        installNewGameDefaults()
        Profile.loaded = true
        return
    end
    local data, err = SaveGame.ReadData(SLOT)
    if err and err ~= "" then Log.info("[PROFILE] read err: " .. err) end
    if not Profile.deserialize(data) then installNewGameDefaults() end
    Profile.loaded = true
    Log.info("[PROFILE] loaded money=" .. Profile.money .. " stashKinds=" .. Profile.stashCount())
end

function Profile.save()
    if not hasSaveApi() then return end
    local ok, err = SaveGame.WriteData(SLOT, Profile.serialize())
    Log.info("[PROFILE] saved ok=" .. tostring(ok) .. (err and err ~= "" and (" err=" .. err) or ""))
end

function Profile.stashCount()
    local n = 0
    for _ in pairs(Profile.stash) do n = n + 1 end
    return n
end

function Profile.addItem(id, count)
    Profile.stash[id] = (Profile.stash[id] or 0) + (count or 1)
end

return Profile
