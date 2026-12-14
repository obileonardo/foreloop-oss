#include <metal_stdlib>
using namespace metal;

struct Role {
    float4 source, target, ink;
};

int fillAt(texture2d<float, access::read> input, int2 point, constant Role *roles, uint count) {
    if (any(point < 0) || any(point >= int2(input.get_width(), input.get_height()))) return -1;
    const float4 color = input.read(uint2(point));
    if (color.a < 0.98) return -1;
    for (uint i = 0; i < count; ++i) {
        if (all(abs(color.rgb - roles[i].source.rgb) <= 1.6 / 255.0)) return int(i);
    }
    return -1;
}

// Sampling the top and bottom of two adjacent cells keeps a colored letter or a block cursor
// out of the mask. An enclosed full-block glyph inherits the role of its surrounding cells.
int backgroundRole(texture2d<float, access::read> input, int2 origin, int2 cell, constant Role *roles, uint count) {
    const int2 first = origin + int2(max(1, cell.x / 5), max(1, cell.y / 10));
    const int2 below = int2(max(1, cell.x / 2), cell.y - 2 * max(1, cell.y / 10) - 1);
    const int center = fillAt(input, first, roles, count);
    const int left = fillAt(input, first - int2(cell.x, 0), roles, count);
    const int right = fillAt(input, first + int2(cell.x, 0), roles, count);
    if (center >= 0 && (left == center || right == center) && fillAt(input, first + below, roles, count) == center)
        return center;
    return left >= 0 && left == right ? left : -1;
}

kernel void agentHighlights(texture2d<float, access::read> input [[texture(0)]],
                            texture2d<float, access::write> output [[texture(1)]],
                            constant int4 &grid [[buffer(0)]], constant Role *roles [[buffer(1)]],
                            constant float4 *inks [[buffer(2)]], constant uint2 &counts [[buffer(3)]],
                            uint3 groupID [[threadgroup_position_in_grid]], uint3 localID [[thread_position_in_threadgroup]]) {
    const int2 cell = grid.xy;
    const int2 origin = int2(groupID.xy) * cell + grid.zw;
    threadgroup int region;
    if (all(localID == uint3(0))) region = backgroundRole(input, origin, cell, roles, counts.x);
    threadgroup_barrier(mem_flags::mem_threadgroup);
    for (int y = int(localID.y); y < cell.y; y += 8) {
        for (int x = int(localID.x); x < cell.x; x += 8) {
            const int2 p = origin + int2(x, y);
            if (any(p < 0) || any(p >= int2(output.get_width(), output.get_height()))) continue;
            float4 result = 0;
            if (region >= 0) {
                const Role role = roles[region];
                const float4 original = input.read(uint2(p));
                const float3 color = original.rgb;
                const float3 delta = color - role.source.rgb;
                if (original.a > 0.98) {
                    if (all(abs(delta) < 2.0 / 255.0)) {
                        result = role.target;
                    } else if (role.source.w > 0.5 && max(color.r, max(color.g, color.b)) - min(color.r, min(color.g, color.b)) < 0.025) {
                        // Grok draws muted neutral labels and box rules inside the picker.
                        // Lift the grey ramp while retaining the anti-aliased edges of each glyph.
                        float weight = smoothstep(0.0f, 0.45f, max(0.0f, delta.g));
                        result = float4(mix(role.target.rgb, role.ink.rgb, weight), 1);
                    } else {
                        // Fit the original glyph coverage. Keep diagnostic and arbitrary artwork
                        // when its color is not on a known text-to-background blend.
                        float best = 1.0, coverage = 0;
                        for (uint i = 0; i < counts.y; ++i) {
                            const float3 direction = inks[i].rgb - role.source.rgb;
                            const float weight = clamp(dot(delta, direction) / max(0.0001f, dot(direction, direction)), 0.0f, 1.0f);
                            const float3 residual = delta - direction * weight;
                            const float error = dot(residual, residual);
                            if (error < best) { best = error; coverage = weight; }
                        }
                        result = best < 0.006 ? float4(mix(role.target.rgb, role.ink.rgb, coverage), 1) : original;
                    }
                }
            }
            output.write(result, uint2(p));
        }
    }
}
