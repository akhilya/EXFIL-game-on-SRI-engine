local State = require("shared.gamestate")
local Music = require("shared.music")

local targets = {}
local buffers = {}
local shaders = {}

local SUN_DIR = { 0.654, 0.696, 0.295 }

local function tune()
    local t = State.visualTune or {}
    return {
        threshold = t.threshold or 1.05,
        bloomIntensity = t.bloom or 0.75,
        fogDensity = t.fogDensity or 0.024,
        fogFalloff = t.fogFalloff or 0.14,
        rayIntensity = t.rays or 0.28,
        rayLength = t.rayLength or 0.4,
        flare = t.flare or 0.6,
        vignette = t.vignette or 0.55,
        ao = t.ao or 0.42,
        aoRadius = t.aoRadius or 0.8,
        ssgi = t.ssgi or 0.95,
    }
end

local function applyTune()
    local v = tune()
    if not buffers.composite then return end
    buffers.bright:Set { Threshold = v.threshold, Knee = 0.6, Intensity = 1.0 }
    buffers.composite:Set {
        SunDirection = SUN_DIR,
        BloomIntensity = v.bloomIntensity,
        FogColor = { 0.14, 0.17, 0.23 },
        FogDensity = v.fogDensity,
        FogHeightFalloff = v.fogFalloff,
        RayIntensity = v.rayIntensity,
        RayLength = v.rayLength,
        FlareIntensity = v.flare,
        FlareTint = { 0.45, 0.55, 0.8 },
        Vignette = v.vignette,
        LampColor = { 1.0, 1.0, 1.0 },
        AOIntensity = v.ao,
        AORadius = v.aoRadius,
        SSGIIntensity = v.ssgi,
    }
end

function OnStart()
    local ok, err = pcall(function()
        shaders.bright = Render.LoadShader("game/effects/bright.postprocess.json")
        shaders.blur = Render.LoadShader("game/effects/blur.postprocess.json")
        shaders.composite = Render.LoadShader("game/effects/composite.postprocess.json")

        targets.bloomA = Render.CreateRenderTarget { scale = 0.25, format = "RGBA16F" }
        targets.bloomB = Render.CreateRenderTarget { scale = 0.25, format = "RGBA16F" }

        buffers.bright = Render.CreateConstantBuffer {
            shader = shaders.bright, name = "BrightParams",
            values = { Threshold = 0.5, Knee = 0.35, Intensity = 1.0 },
        }
        buffers.blurH = Render.CreateConstantBuffer {
            shader = shaders.blur, name = "BlurParams",
            values = { Horizontal = 1.0 },
        }
        buffers.blurV = Render.CreateConstantBuffer {
            shader = shaders.blur, name = "BlurParams",
            values = { Horizontal = 0.0 },
        }
        buffers.composite = Render.CreateConstantBuffer {
            shader = shaders.composite, name = "CompositeParams",
            values = {},
        }
        applyTune()

        Render.AddFullscreenPass {
            name = "exfil-atmosphere",
            stage = Render.Stage.BeforeTonemap,
            order = 10,
            execute = function(ctx, frame)
                ctx:SetPixelShader(shaders.bright)
                ctx:SetRenderTarget(targets.bloomA)
                ctx:BindTexture(0, frame.inputColor)
                ctx:BindConstantBuffer(5, buffers.bright)
                ctx:DrawFullscreen()
                -- 2. blurH: bloomA → bloomB
                ctx:SetPixelShader(shaders.blur)
                ctx:SetRenderTarget(targets.bloomB)
                ctx:BindTexture(0, targets.bloomA)
                ctx:BindConstantBuffer(5, buffers.blurH)
                ctx:DrawFullscreen()
                ctx:SetRenderTarget(targets.bloomA)
                ctx:BindTexture(0, targets.bloomB)
                ctx:BindConstantBuffer(5, buffers.blurV)
                ctx:DrawFullscreen()
                -- 4. composite: inputColor + depth + bloomA → outputColor
                ctx:SetPixelShader(shaders.composite)
                ctx:SetRenderTarget(frame.outputColor)
                ctx:BindTexture(0, frame.inputColor)
                ctx:BindTexture(1, frame.depth)
                ctx:BindTexture(2, targets.bloomA)
                ctx:BindConstantBuffer(5, buffers.composite)
                ctx:DrawFullscreen()
            end,
        }
    end)
    Log.info("[VIS] init " .. tostring(ok) .. " " .. tostring(err))
end

local curFade = 0.0

function OnUpdate(dt)
    local fdt = math.min(dt, 0.05)
    local target = State.fadeTarget or 0.0
    if math.abs(curFade - target) > 0.001 then
        local step = fdt * (State.fadeSpeed or 3.2)
        curFade = curFade + math.max(-step, math.min(step, target - curFade))
        if math.abs(curFade - target) <= 0.001 then
            curFade = target
            State.fadeSpeed = nil
        end
    end
    State.fadeCur = curFade
    hudTime = (hudTime or 0) + dt
    if State.testMusicEnd then
        State.testMusicEnd = nil
        Music.forceEndForTest()
    end
    Music.update(dt, State.mode, State.hubRadioOn ~= false)
    if buffers.composite then
        local baseVignette = tune().vignette
        local targetVignette = baseVignette + ((State.playerCrouched and not State.paused) and 0.24 or 0.0)
        State.stealthVignette = (State.stealthVignette or baseVignette) + (targetVignette - (State.stealthVignette or baseVignette)) * math.min(1, dt * 5.5)
        buffers.composite:Set("FadeAmount", curFade)
        buffers.composite:Set { HurtFx = State.hurtFx or 0.0, HudTime = hudTime, Vignette = State.stealthVignette }
        if State.camF and State.camR and State.camU then
            buffers.composite:Set {
                CamForward = State.camF,
                CamRight = State.camR,
                CamUp = State.camU,
                TanHalfFovY = 0.6494,
            }
        end
    end

    tuneT = (tuneT or 0) + dt
    if tuneT >= 0.5 then
        tuneT = 0
        if State.visualTune then
            applyTune()
        end
    end
end
