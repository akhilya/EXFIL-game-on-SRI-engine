#include <engine/MaterialTemplate.hlsl>

// Трава: ветер в вершинном шейдере. Вес качки - из UV внутри ячейки атласа:
// низ карточки (корни) frac маленький → вес 0, верх (кончики) → вес 1.
void PatchGBufferVertex(inout MaterialVertex vertex) {
    float cellV = frac(vertex.uv.y * 8.0);
    float w = saturate((cellV - 0.06) / 0.75);
    w = w * w;
    float t = Frame.simulationTimeSeconds;
    float3 p = vertex.position.xyz;
    // фаза из object-space позиции: каждый кустик машет в своём ритме
    float phase = p.x * 0.71 + p.z * 1.13;
    // основная волна + порывистая низкочастотная + дрожание кончиков
    float sway = sin(t * 1.9 + phase) * 0.045
               + sin(t * 0.53 + phase * 0.23) * 0.06
               + sin(t * 4.7 + phase * 2.3) * 0.012;
    float swayZ = cos(t * 1.63 + phase * 0.87) * 0.032;
    vertex.position.x += sway * w;
    vertex.position.z += swayZ * w;
}

// alpha-cutout: травинки атласа режутся по альфе - чёрные непрозрачные ореолы убираются
void PatchGBufferSurface(GBufferInput input, inout MaterialSurface surface) {
    clip(surface.albedo.a - 0.5);
}
