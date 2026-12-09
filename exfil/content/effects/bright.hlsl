// bright.hlsl - bright-pass для bloom: мягкий порог по яркости, выход HDR.
Texture2D SceneColor : register(t0);
SamplerState LinearClampSampler : register(s1);

cbuffer BrightParams : register(b5) {
    float Threshold;
    float Knee;
    float Intensity;
    float Pad0;
};

float4 PSMain(float4 position : SV_POSITION, float2 uv : TEXCOORD0) : SV_Target {
    float3 c = SceneColor.SampleLevel(LinearClampSampler, uv, 0).rgb;
    float lum = dot(c, float3(0.2126, 0.7152, 0.0722));
    // непрерывный вес через всё колено: прежний max(soft^2, hard) прыгал 0.25→1.0 ровно
    // на пороге - целые склоны пересекали его разом при повороте и bloom-энергия щёлкала
    float weight = smoothstep(Threshold - Knee, Threshold + Knee, lum);
    return float4(c * weight * Intensity, 1.0);
}
