#include <engine/MaterialTemplate.hlsl>

// постапок-атлас: alpha-cutout только в пиксельном шейдере.
// 97% атласа непрозрачны (alpha=1), 3% — фон травы/веток (alpha=0) —
// discard убирает чёрные непрозрачные ореолы у растительности,
// не трогая полупрозрачность остальных материалов игры
void PatchGBufferSurface(GBufferInput input, inout MaterialSurface surface) {
    clip(surface.albedo.a - 0.5);
}
