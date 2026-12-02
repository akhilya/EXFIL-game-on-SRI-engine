Properties = {
    mapId = "zastava",
}

local State = require("shared.gamestate")
local Maps = require("shared.maps")
local Combat = require("shared.combat")

function OnStart()
    Combat.reset()
    local map = Maps[Properties.mapId]
    if not map then
        Log.info("[RAID-SETUP] unknown mapId " .. tostring(Properties.mapId))
        return
    end
    State.currentMap = map
    State.extractions = map.extracts
    State.raidDuration = map.raidMinutes * 60
    State.raidTime = 0
    State.lastBannerZone = nil
    State.pendingBanner = {
        title = map.title or map.name,
        sub = "ЗОНА РЕЙДА",
        kind = "level",
        force = true,
    }
    Audio.Play2D("game/audio/ambient_wind.wav", { looping = true, volume = 0.20, scope = "scene" })
    local aok, aerr = Audio.Play2D("game/audio/ambient_distant.mp3", { looping = true, volume = 0.06, scope = "scene" })
    if not aok then Log.warning("[RAID-SETUP] ambient mp3 failed: " .. tostring(aerr)) end
    Log.info("[RAID-SETUP] map " .. map.name .. " extracts=" .. #map.extracts .. " duration=" .. State.raidDuration)
end
