// blur.hlsl — сепарабельный гаусс 9 тапов, размер читается из текстуры, направление флагом.
Texture2D Src : register(t0);
SamplerState LinearClampSampler : register(s1);

cbuffer BlurParams : register(b5) {
    float Horizontal;  // 1 = горизонтальный проход, 0 = вертикальный
    float Pad0;
    float Pad1;
    float Pad2;
};

static const float W[5] = { 0.227027, 0.1945946, 0.1216216, 0.054054, 0.0162162 };

float4 PSMain(float4 position : SV_POSITION, float2 uv : TEXCOORD0) : SV_Target {
    uint w, h;
    Src.GetDimensions(w, h);
    float2 texel = float2(Horizontal / (float)w, (1.0 - Horizontal) / (float)h);
    float3 acc = Src.SampleLevel(LinearClampSampler, uv, 0).rgb * W[0];
    [unroll]
    for (int i = 1; i < 5; ++i) {
        float2 off = texel * (float)i * 1.5;
        acc += Src.SampleLevel(LinearClampSampler, uv + off, 0).rgb * W[i];
        acc += Src.SampleLevel(LinearClampSampler, uv - off, 0).rgb * W[i];
    }
    return float4(acc, 1.0);
}
