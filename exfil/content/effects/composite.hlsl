// composite.hlsl - атмосферный композит EXFIL v2:
// - адаптивная пикселизация: близкая геометрия чанкуется в виртуальную сетку, дальняя и небо - нет
// - высотный туман из реконструкции мира по depth
// - god rays v2: марш по depth в сторону луны - настоящие световые шахты сквозь силуэты
// - flare v2: процедурные призраки от видимости луны (не от шума bloom - тот мерцал)
// - bloom, виньетка, RE-фейд. Всё до тонмапа.
Texture2D SceneColor : register(t0);
Texture2D DepthTex : register(t1);
Texture2D BloomTex : register(t2);
SamplerState PointClampSampler : register(s0);
SamplerState LinearClampSampler : register(s1);

struct EngineViewData {
    float4x4 viewMatrix;
    float4x4 projectionMatrix;
    float4x4 invViewProj;
    float3 cameraPos;
    float2 viewportSize;
};
cbuffer EngineView : register(b1) { EngineViewData View; }

cbuffer CompositeParams : register(b5) {
    float3 SunDirection;    // world-направление К луне/солнцу (нормированное)
    float BloomIntensity;
    float3 FogColor;        // линейный HDR цвет тумана
    float FogDensity;
    float FogHeightFalloff;
    float RayIntensity;
    float RayLength;        // доля экранного пути к луне на один проход лучей
    float FlareIntensity;   // сила процедурных призраков (v2 - стабильные)
    float3 FlareTint;
    float Vignette;
    float3 LampColor;       // тёплый отскок от фонарей в тумане (множитель tint)
    float FadeAmount;      // RE-стиль затемнение переходов интерьеров (0..1)
    float3 CamForward;     // базис камеры из Lua - матрицы View в пост-проходе ненадёжны
    float TanHalfFovY;     // tan(fovY/2) - вертикальный тангенс половины угла
    float3 CamRight;
    float AOIntensity;
    float3 CamUp;
    float AORadius;
    float SSGIIntensity;
    float HurtFx;        // 0..1 - ранение: радиальный блюр, просадка контраста, красная виньетка
    float HudTime;       // секунды - фаза пульсации
    float HurtPad;
};

static const int RAY_STEPS = 26;

// открытость неба по глубине: reverse-Z - небо ровно 0, любая геометрия >= ~8e-4.
// билинейный сэмпл даёт дробные значения у силуэтных кромок - мягкие края шахт
float openness(float dz) {
    return 1.0 - smoothstep(2e-6, 6e-5, dz);
}

float4 PSMain(float4 position : SV_POSITION, float2 uv : TEXCOORD0) : SV_Target {
    // --- единая целочисленная PS1-пикселизация (~360p по вертикали) ---
    // чуть более чёткая сетка без глубинного разрыва: геометрия и туман ложатся на одну сетку.
    float2 vp = max(View.viewportSize, float2(1.0, 1.0));
    float pixelScale = max(1.0, floor(vp.y / 360.0 + 0.5));
    float2 vgrid = vp / pixelScale;
    float2 suv = (floor(position.xy / pixelScale) + 0.5) * pixelScale / vp;

    float3 scene = SceneColor.SampleLevel(PointClampSampler, suv, 0).rgb;

    // мировой луч взгляда считаем от suv - туман, горизонт и небо совпадают с пиксельной сеткой
    float2 ndcXY = float2(suv.x * 2.0 - 1.0, 1.0 - suv.y * 2.0);
    float aspect = vp.x / vp.y;
    float tanX = TanHalfFovY * aspect;
    float3 dir = normalize(CamForward + CamRight * (ndcXY.x * tanX) + CamUp * (ndcXY.y * TanHalfFovY));

    // --- олдскульный PS1 дистанционный туман / дымка ---
    // ближняя зона до 8м чистая (хаб и ближний бой не мылятся), дальше плотность плавно нарастает
    // и ограничивает дальнюю видимость к 55-90м; у земли и на горизонте дымка чуть гуще.
    float z = DepthTex.SampleLevel(PointClampSampler, suv, 0).r;
    float viewZ = clamp(0.08 / max(z, 1e-5), 0.08, 240.0);
    float fogDist = max(0.0, viewZ - 8.0);
    float groundFactor = 1.0 + saturate(0.25 - dir.y) * saturate(FogHeightFalloff * 2.5) * 0.45;
    float fogBase = 1.0 - exp(-pow(fogDist * FogDensity * groundFactor, 1.35));
    float mistWave = sin(dir.x * 5.0 + HudTime * 0.18) * cos(dir.z * 5.0 - HudTime * 0.14)
                   + 0.5 * sin((dir.x - dir.z) * 9.0 + dir.y * 6.0 + HudTime * 0.25);
    float fogAmount = saturate(fogBase + mistWave * 0.035 * fogBase * (1.0 - fogBase));
    float sky = step(z, 1e-6);
    float horizon = 1.0 - smoothstep(-0.02, 0.30, dir.y);
    float skyFog = lerp(0.32, 0.94, horizon);
    fogAmount = saturate(lerp(fogAmount, skyFog, sky));
    scene = lerp(scene, FogColor * LampColor, fogAmount);

    // --- SSAO: depth-only спиральное затенение (screen-space ambient occlusion) ---
    // контактное затенение глубины - главный дешёвый вклад в ощущение GI:
    // углы, стыки геометрии, основания объектов темнеют - сцена перестаёт быть «воздушной»
    if (AOIntensity > 0.001 && sky < 0.5) {
        float ScrAspectRcp = max(View.viewportSize.y, 1.0) / max(View.viewportSize.x, 1.0);
        // пер-пиксельный поворот спирали - шумовой паттерн вместо бендинга, съедается дизерингом
        float hn = frac(sin(dot(floor(uv * vgrid * 4.0), float2(12.9898, 78.233))) * 43758.5453);
        float rot = hn * 6.2831853;
        float cs = cos(rot), sn = sin(rot);
        // uv-радиус из мирового: ближе - шире на экране, тапы в относительных единицах
        float ruv = AORadius / max(viewZ * TanHalfFovY, 0.05) * 0.5;
        ruv = min(ruv, 0.06); // кламп: близкая геометрия не размазывает затенение на весь экран
        float occ = 0.0;
        float wacc = 0.0;
        float3 gather = 0.0;
        float gw = 0.0;
        [unroll]
        for (int a = 0; a < 8; ++a) {
            float fi = (float)a;
            float ang = fi * 2.39996; // золотой угол - равномерная спираль без осей
            float2 dir2 = float2(cos(ang), sin(ang));
            dir2 = float2(dir2.x * cs - dir2.y * sn, dir2.x * sn + dir2.y * cs);
            float rad = ruv * (0.25 + 0.75 * fi / 7.0); // кольца от центра наружу
            float2 tuv = uv + dir2 * float2(rad * ScrAspectRcp, rad);
            float zt = DepthTex.SampleLevel(PointClampSampler, tuv, 0).r;
            float vzt = clamp(0.08 / max(zt, 1e-5), 0.08, 240.0);
            float diff = viewZ - vzt; // >0 - сосед ближе центра: кандидат в окклюдеры
            // окно затенения: ближе 4см не считаем (своя поверхность), дальше радиуса - кап
            float o = smoothstep(0.04, AORadius * 0.9, diff) * (1.0 - smoothstep(AORadius * 1.5, AORadius * 3.0, diff));
            // дальние тапы затухают - иначе дальняя стена затеняет всё подряд
            float distW = exp(-max(vzt - viewZ, 0.0) * 0.5);
            occ += o * distW;
            wacc += 1.0;
            // SSGI: сбор цвета той же поверхности - отскок. глубина близка к центральной
            // = сосед лежит в той же микрогеометрии и реально светит на этот пиксель
            float depthW = 1.0 - saturate(abs(diff) / max(AORadius * 2.0, 0.1));
            depthW *= depthW;
            gather += SceneColor.SampleLevel(LinearClampSampler, tuv, 0).rgb * depthW;
            gw += depthW;
        }
        float ao = 1.0 - AOIntensity * saturate(occ / max(wacc, 1e-4));
        // AO слабеет с расстоянием - там его съедает туман, а шуму было бы больше
        ao = lerp(1.0, ao, exp(-viewZ * 0.03));
        scene *= ao;
        // отскок: малая доля соседнего света. яркие соседи (костры, лунные поляны)
        // доминируют в среднем сами собой - направленность цветового bleeding бесплатна.
        // затухание с расстоянием и в тумане - иначе дальнее небо подкрашивает горизонт
        if (SSGIIntensity > 0.001) {
            float3 gi = gather / max(gw, 1e-4);
            float giFade = exp(-viewZ * 0.03) * (1.0 - fogAmount * 0.7);
            scene += gi * SSGIIntensity * 0.18 * giFade;
        }
    }

    // --- процедурное небо: звёзды, луна, лунное гало (только фон, в той же PS1-сетке) ---
    if (sky > 0.5) {
        // звёзды: хеш-сетка на небесной сфере, яркость варьируется вторым хешем
        float3 scaled = dir * 140.0;
        float3 cell = floor(scaled);
        float3 fpos = frac(scaled) - 0.5;
        float h1 = frac(sin(dot(cell, float3(12.9898, 78.233, 45.164))) * 43758.5453);
        float h2 = frac(h1 * 913.73);
        float sdist = length(fpos);
        float aa = 0.06;
        float core = 1.0 - smoothstep(0.30 - aa, 0.30 + aa, sdist);
        float star = step(0.994, h1) * core * (0.25 + h2 * h2 * 1.1);
        star *= smoothstep(-0.02, 0.14, dir.y);
        scene += star * float3(0.82, 0.9, 1.1);

        // луна: резкий диск + мягкое гало вокруг направления SunDirection
        float mdot = dot(dir, normalize(SunDirection));
        float disc = smoothstep(0.99955, 0.99992, mdot);
        float3 mc = floor(dir * 260.0);
        float crater = 0.88 + 0.12 * frac(sin(dot(mc, float3(26.31, 57.97, 13.77))) * 24634.63);
        float halo = pow(saturate(mdot), 320.0) * 0.55;
        scene += disc * crater * 3.2 * float3(0.95, 0.97, 1.05);
        scene += halo * float3(0.42, 0.5, 0.72);
    }

    // --- bloom ---
    float3 bloom = BloomTex.SampleLevel(LinearClampSampler, uv, 0).rgb;
    scene += bloom * BloomIntensity * (1.0 + HurtFx * 2.4);

    // --- позиция луны на экране: аналитически из камерного базиса (надёжно),
    //     а не из View-матриц пост-прохода (документированно ненадёжны) ---
    float3 sd = normalize(SunDirection);
    float sx = dot(sd, CamRight);
    float sy = dot(sd, CamUp);
    float sz = dot(sd, CamForward);          // >0 - луна перед камерой
    float2 sunUV = float2(0.5 + 0.5 * sx / (sz * tanX), 0.5 - 0.5 * sy / (sz * TanHalfFovY));
    // плавная видимость: фейд у плоскости камеры + широкий фейд у краёв кадра
    float wvis = smoothstep(-0.05, 0.35, sz);
    float2 edgeDist = min(sunUV, 1.0 - sunUV);
    float edgeVis = saturate(min(edgeDist.x, edgeDist.y) * 2.5 + 0.15);

    // --- god rays v2: марш по depth в сторону луны ---
    // накапливаем долю открытого неба вдоль пути: силуэты сосен/зданий режут луч на шахты.
    // видимость только от угла взгляд-луна: луна высоко и почти всегда вне кадра,
    // но шахты через деревья обязаны жить и тогда - это главная игровая ситуация
    if (wvis > 0.001 && RayIntensity > 0.0) {
        float vis = wvis;
        float2 delta = (sunUV - uv) * RayLength / (float)RAY_STEPS;
        float2 pos = uv;
        float acc = 0.0;
        float wsum = 0.0;
        float weight = 1.0;
        [unroll]
        for (int i = 0; i < RAY_STEPS; ++i) {
            pos += delta;
            float dz = DepthTex.SampleLevel(LinearClampSampler, pos, 0).r;
            acc += openness(dz) * weight;
            wsum += weight;
            weight *= 0.95;
        }
        float shafts = acc / max(wsum, 1e-4);
        // лучи светлеют лунным оттенком, сила умеренная - атмосфера, не прожектор
        scene += shafts * vis * RayIntensity * float3(0.55, 0.65, 0.9);
    }

    // --- flare v2: процедурные призраки от видимости луны ---
    // видимость = доля открытого неба в малом диске вокруг позиции луны:
    // луна плавно тонет за силуэтами - призраки затухают без щелчков, шума сцены здесь нет вообще
    if (FlareIntensity > 0.0 && wvis > 0.001) {
        float moonVis = 0.0;
        [unroll]
        for (int k = 0; k < 8; ++k) {
            float ang = (float)k * 0.7853982;
            float2 tapUV = sunUV + float2(cos(ang), sin(ang)) * 0.012;
            float dz = DepthTex.SampleLevel(LinearClampSampler, tapUV, 0).r;
            moonVis += openness(dz);
        }
        // центральный тап весомее
        moonVis += openness(DepthTex.SampleLevel(LinearClampSampler, sunUV, 0).r) * 2.0;
        moonVis /= 10.0;
        float flareOn = moonVis * wvis * edgeVis;
        if (flareOn > 0.003) {
            float2 center = float2(0.5, 0.5);
            float2 axis = center - sunUV;
            // три призрака классических пропорций вдоль оси луна-центр: мягкие диски
            float f = 0.0;
            float2 gp = center + axis * 0.45;
            float r = length((uv - gp) * float2(aspect, 1.0));
            f += smoothstep(0.045, 0.018, r) * 0.5;
            gp = center + axis * 0.95;
            r = length((uv - gp) * float2(aspect, 1.0));
            f += smoothstep(0.075, 0.03, r) * 0.3;
            gp = center + axis * 1.6;
            r = length((uv - gp) * float2(aspect, 1.0));
            f += smoothstep(0.05, 0.02, r) * 0.2;
            // лёгкий общий ореол вокруг самой луны
            float sr = length((uv - sunUV) * float2(aspect, 1.0));
            f += smoothstep(0.14, 0.02, sr) * 0.35;
            scene += FlareTint * f * flareOn * FlareIntensity;
        }
    }

    // --- виньетка ---
    float2 vc = uv - 0.5;
    float vig = 1.0 - dot(vc, vc) * Vignette;
    scene *= saturate(vig);

    // --- ранение: радиальный блюр, просадка контраста, красная пульсирующая виньетка ---
    if (HurtFx > 0.002) {
        float2 hc = uv - 0.5;
        // радиальный блюр к центру - контузионная расфокусировка, разумная замена motion blur в один проход
        float3 acc = scene;
        float wsum = 1.0;
        for (int bi = 1; bi <= 5; ++bi) {
            float2 buv = uv - hc * (bi * 0.018 * HurtFx);
            acc += SceneColor.SampleLevel(LinearClampSampler, buv, 0).rgb;
            wsum += 1.0;
        }
        scene = lerp(scene, acc / wsum, saturate(HurtFx * 1.15) * 0.65);
        // контраст падает: картинка плывёт к серому среднему
        float luma = dot(scene, float3(0.3, 0.6, 0.1));
        scene = lerp(scene, luma.xxx * 0.9 + 0.04, HurtFx * 0.55);
        // красная виньетка пульсирует - кровь в глазах в такт сердцу
        float pulse = 0.62 + 0.38 * sin(HudTime * 7.0);
        float edge = saturate(dot(hc, hc) * 2.6);
        scene = lerp(scene, float3(0.30, 0.015, 0.008), edge * HurtFx * pulse);
    }

    // --- RE-фейд переходов интерьеров: затемнение всего кадра ---
    scene *= (1.0 - saturate(FadeAmount));

    return float4(scene, 1.0);
}
