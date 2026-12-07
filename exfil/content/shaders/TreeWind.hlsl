#include <engine/MaterialTemplate.hlsl>

// Ветер на деревьях и кустах: плавный изгиб кроны/ствола + живой трепет внешних веток.
// Применяется и к G-buffer, и к теням, чтобы тени качались синхронно с кроной.
void ApplyTreeWind(inout MaterialVertex vertex) {
    float h = max(0.0, vertex.position.y);
    // Корни (y <= 0.15) жёстко сидят в земле
    float bendW = saturate((h - 0.15) / 10.5);
    bendW = bendW * bendW;

    float radial = length(vertex.position.xz);
    float leafW = saturate((h - 1.2) / 5.5) * saturate(radial / 1.5);

    float t = Frame.simulationTimeSeconds;
    float3 worldOrigin = float3(Object.worldMatrix[3][0], Object.worldMatrix[3][1], Object.worldMatrix[3][2]);
    float treePhase = worldOrigin.x * 0.17 + worldOrigin.z * 0.23;
    float gustPhase = worldOrigin.x * 0.06 - worldOrigin.z * 0.08;

    // Порывы ветра, бегущие по лесу
    float gust = 0.68 + 0.32 * sin(t * 0.42 + gustPhase) + 0.20 * sin(t * 0.19 - gustPhase * 0.6);

    // Основное покачивание дерева
    float swayX = (sin(t * 1.15 + treePhase) * 0.28 + sin(t * 0.52 + treePhase * 0.4) * 0.18) * gust;
    float swayZ = (cos(t * 0.96 + treePhase * 1.1) * 0.20 + cos(t * 0.44 - treePhase * 0.3) * 0.14) * gust;

    // Мелкий трепет внешних веток и листвы
    float vPhase = vertex.position.x * 1.9 + vertex.position.z * 2.3 + treePhase;
    float flutterX = sin(t * 3.8 + vPhase) * 0.095 * gust;
    float flutterY = cos(t * 3.3 + vPhase * 1.3) * 0.045 * gust;
    float flutterZ = cos(t * 3.5 + vPhase * 0.8) * 0.085 * gust;

    vertex.position.x += swayX * bendW + flutterX * leafW;
    vertex.position.y += flutterY * leafW;
    vertex.position.z += swayZ * bendW + flutterZ * leafW;
}

void PatchGBufferVertex(inout MaterialVertex vertex) {
    ApplyTreeWind(vertex);
}

void PatchShadowVertex(inout MaterialVertex vertex) {
    ApplyTreeWind(vertex);
}

void PatchGBufferSurface(GBufferInput input, inout MaterialSurface surface) {
    clip(surface.albedo.a - 0.5);
}
