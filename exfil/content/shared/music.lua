local Music = {}

local Pools = {
    shelter = {
        { id = "shelter_1", path = "game/audio/music/shelter_1.mp3", duration = 141.20 },
        { id = "shelter_2", path = "game/audio/music/shelter_2.mp3", duration = 150.56 },
    },
    raid = {
        { id = "raid_1", path = "game/audio/music/raid_1.mp3", duration = 229.65 },
        { id = "raid_3", path = "game/audio/music/raid_3.mp3", duration = 486.46 },
        { id = "raid_4", path = "game/audio/music/raid_4.mp3", duration = 199.20 },
        { id = "raid_5", path = "game/audio/music/raid_5.mp3", duration = 452.03 },
    },
}

local Volumes = {
    shelter = 0.28,
    raid = 0.24,
}

local seeded = false
local curPool = nil
local curVoice = nil
local curTrack = nil
local wasPlaying = false
local elapsed = 0.0
local gapTimer = 0.35
local lastTrackByPool = {}

local function ensureSeed(dt)
    if seeded then return end
    seeded = true
    local s = 0
    local okT, tv = pcall(function() return os and os.time and os.time() or 0 end)
    if okT and type(tv) == "number" then s = s + tv end
    local okC, cv = pcall(function() return os and os.clock and math.floor(os.clock() * 10000) or 0 end)
    if okC and type(cv) == "number" then s = s + cv end
    s = s + math.floor((dt or 0.016) * 100000)
    math.randomseed(s)
    math.random(); math.random(); math.random()
end

local function pickRandom(poolName, excludeId)
    local pool = Pools[poolName]
    if not pool or #pool == 0 then return nil end
    if #pool == 1 then return pool[1] end
    local candidates = {}
    for _, tr in ipairs(pool) do
        if tr.id ~= excludeId then
            candidates[#candidates + 1] = tr
        end
    end
    if #candidates == 0 then candidates = pool end
    return candidates[math.random(1, #candidates)]
end

local function stopCurrent(fadeSec)
    if curVoice then
        local v = curVoice
        curVoice = nil
        pcall(function()
            if v:IsValid() then
                if fadeSec and fadeSec > 0.01 then
                    v:Fade(0.0, fadeSec, true)
                else
                    v:Stop()
                end
            end
        end)
    end
    curTrack = nil
    wasPlaying = false
    elapsed = 0.0
end

local function startTrack(poolName, excludeId)
    local tr = pickRandom(poolName, excludeId)
    if not tr then
        gapTimer = 3.0
        return
    end
    local ok, voiceOrNil, err = pcall(Audio.Play2D, tr.path, {
        looping = false,
        bus = "Music",
        loading = "Streamed",
        volume = Volumes[poolName] or 0.25,
        scope = "session",
    })
    if not ok or not voiceOrNil then
        Log.warning("[MUSIC] play failed " .. tr.id .. ": " .. tostring(ok and err or voiceOrNil))
        gapTimer = 2.5
        return
    end
    curVoice = voiceOrNil
    curTrack = tr
    curPool = poolName
    wasPlaying = false
    elapsed = 0.0
    lastTrackByPool[poolName] = tr.id
    Log.info(string.format("[MUSIC] play %s -> %s (%s)", poolName, tr.id, tr.path))
end

function Music.update(dt, mode, hubEnabled)
    if mode ~= "hub" and mode ~= "raid" then return end
    ensureSeed(dt)
    local okAvail, avail = pcall(Audio.IsAvailable)
    if not okAvail or not avail then return end

    local wantPool = (mode == "hub") and "shelter" or "raid"
    local stepDt = math.min(dt or 0.016, 0.25)

    if wantPool == "shelter" and hubEnabled == false then
        if curVoice then
            stopCurrent(0.40)
            Log.info("[MUSIC] shelter muted by radio")
        end
        curPool = "shelter"
        gapTimer = 0.15
        return
    end

    if curPool ~= wantPool then
        stopCurrent(0.85)
        curPool = wantPool
        gapTimer = 0.25
    end

    if curVoice and curTrack then
        elapsed = elapsed + stepDt
        local okV, valid = pcall(function() return curVoice:IsValid() end)
        local st = "Invalid"
        if okV and valid then
            local okS, status = pcall(function() return curVoice:GetStatus() end)
            if okS and status then st = status end
        end
        if st == "Playing" then
            wasPlaying = true
        end
        local finished = (not okV) or (not valid)
            or ((st == "Finished" or st == "Stopped" or st == "Invalid") and (wasPlaying or elapsed >= 3.0))
            or (elapsed >= (curTrack.duration + 1.5))
        if finished then
            Log.info(string.format("[MUSIC] finished %s/%s after %.1fs -> queuing next", curPool, curTrack.id, elapsed))
            curVoice = nil
            curTrack = nil
            wasPlaying = false
            elapsed = 0.0
            gapTimer = 1.2
        end
    else
        gapTimer = gapTimer - stepDt
        if gapTimer <= 0.0 then
            startTrack(curPool, lastTrackByPool[curPool])
        end
    end
end

function Music.forceEndForTest()
    if curVoice then
        pcall(function()
            if curVoice:IsValid() then curVoice:Stop() end
        end)
        wasPlaying = true
    end
end

return Music
