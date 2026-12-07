// ParticleHooks.hlsli — проектные формы партиклов EXFIL.
// appearance 2: вспышка выстрела — четырёхлучевая звезда с горячим ядром
// appearance 3: искра — маленькое жёсткое ядро с резким затуханием
// appearance 4: ударная волна — расходящееся кольцо
// appearance 7: комнатная пыль — рассеяна по объёму помещения, лениво дрейфует во все стороны

uint DustHash(uint x) {
    x ^= x >> 16;
    x *= 0x7feb352du;
    x ^= x >> 15;
    x *= 0x846ca68bu;
    return x ^ (x >> 16);
}

float DustHash01(uint x) {
    return float(DustHash(x) >> 8) / 16777216.0;
}

void ParticleSpawn(inout Particle p) {
    // лёгкая вариация размера по сиду — одинаковые партиклы не выглядят штампованными
    const float variation = float(p.meta.z & 255u) / 255.0;
    if (p.meta.y == 7) {
        uint s = p.meta.z;
        float h1 = DustHash01(s + 11u);
        float h2 = DustHash01(s + 23u);
        float h3 = DustHash01(s + 37u);
        float h4 = DustHash01(s + 53u);
        float h5 = DustHash01(s + 71u);
        float h6 = DustHash01(s + 89u);
        float h7 = DustHash01(s + 101u);
        // Равномерное рассеивание по объёму комнаты вокруг эмиттера (без точки-источника)
        p.positionAge.xyz += float3((h1 * 2.0 - 1.0) * 3.6, (h2 * 2.0 - 1.0) * 1.15, (h3 * 2.0 - 1.0) * 3.6);
        // Ненавязчивый хаотичный дрейф во все стороны (не фонтан вверх)
        p.velocityLifetime.xyz = float3((h4 * 2.0 - 1.0) * 0.08, (h5 * 2.0 - 1.0) * 0.04 - 0.008, (h6 * 2.0 - 1.0) * 0.08);
        p.colorSize.w *= lerp(0.50, 1.15, h7);
        return;
    }
    if (p.meta.y >= 2) p.colorSize.w *= lerp(0.8, 1.25, variation);
}

void ParticleUpdate(inout Particle p, float dt) {
    // искры замедляются быстрее обычного — инерция гаснет
    if (p.meta.y == 3) p.velocityLifetime.xyz *= (1.0 - 2.5 * dt);
    if (p.meta.y == 7) {
        float phase = DustHash01(p.meta.z + 131u) * 6.2831853;
        float age = p.positionAge.w;
        p.velocityLifetime.x += sin(age * 0.75 + phase) * 0.032 * dt;
        p.velocityLifetime.y += cos(age * 0.55 + phase * 1.3) * 0.018 * dt;
        p.velocityLifetime.z += cos(age * 0.68 - phase * 0.7) * 0.032 * dt;
    }
}

float4 ParticleAppearance(Particle p, float2 uv, float life01) {
    const float r = length(uv);
    if (p.meta.y == 2) {
        // звезда: ядро + два перекрестных луча, затухание к концу жизни
        const float core = saturate(1.0 - r * 2.6);
        const float cross1 = saturate(1.0 - abs(uv.x) * 9.0) * saturate(1.0 - abs(uv.y) * 1.8);
        const float cross2 = saturate(1.0 - abs(uv.y) * 9.0) * saturate(1.0 - abs(uv.x) * 1.8);
        const float diag = saturate(1.0 - abs(uv.x + uv.y) * 5.5) * saturate(1.0 - r * 1.4);
        const float shape = saturate(core + cross1 + cross2 + diag * 0.7);
        const float fade = (1.0 - life01) * (1.0 - life01);
        return float4(p.colorSize.rgb, shape * fade);
    }
    if (p.meta.y == 3) {
        // искра: жёсткое ядро, мгновенный спад по краю
        const float core = saturate(1.0 - r * 3.5);
        const float hard = core * core * core;
        return float4(p.colorSize.rgb, hard * (1.0 - life01 * life01));
    }
    if (p.meta.y == 4) {
        // кольцо волны: тонкая расходящаяся окружность
        const float ring = saturate(1.0 - 7.0 * abs(r - lerp(0.2, 0.85, life01)));
        return float4(p.colorSize.rgb, ring * (1.0 - life01) * 0.8);
    }
    if (p.meta.y == 5) {
        // tracer-comet: длинное горячее ядро с мягкими поперечными краями.
        // Реальное направление даёт mesh-beam снаряда, а эта форма добавляет зернистое свечение.
        const float core = saturate(1.0 - abs(uv.x) * 7.0) * saturate(1.0 - abs(uv.y) * 1.35);
        const float hot = saturate(1.0 - r * 2.8) * 1.7;
        const float tail = saturate(1.0 - abs(uv.x + uv.y * 0.25) * 4.2) * saturate(1.0 - abs(uv.y) * 1.8);
        const float shape = saturate(core + hot + tail * 0.55);
        return float4(p.colorSize.rgb, shape * (1.0 - life01 * life01));
    }
    if (p.meta.y == 6) {
        // пороховой дым: мягкий диск с процедурными разрывами, чтобы клубы не были круглыми спрайтами
        const float seed = float(p.meta.z & 1023u) * 0.001;
        const float wobble = sin(uv.x * 9.0 + seed * 31.0) * sin(uv.y * 7.0 - seed * 17.0);
        const float rr = r + wobble * 0.13;
        const float disk = smoothstep(1.0, 0.28, rr);
        const float holes = lerp(0.72, 1.0, saturate(0.5 + 0.5 * sin((uv.x - uv.y) * 11.0 + seed * 19.0)));
        return float4(p.colorSize.rgb, disk * holes * (1.0 - life01));
    }
    if (p.meta.y == 7) {
        // нежная мелкая пылинка: мягкий край + плавное появление и исчезновение
        const float core = smoothstep(1.0, 0.15, r);
        const float bell = sin(saturate(life01) * 3.14159265);
        const float seed = float(p.meta.z & 1023u) * 0.01;
        const float shimmer = 0.75 + 0.25 * sin(life01 * 10.0 + seed);
        return float4(p.colorSize.rgb, core * core * bell * shimmer);
    }
    // запасной мягкий диск
    return float4(p.colorSize.rgb, saturate(1.0 - r * r) * (1.0 - life01));
}
