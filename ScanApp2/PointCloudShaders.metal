#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float4x4 viewMatrix;
    float4x4 projectionMatrix;
};

struct VertexOut {
    float4 position [[position]];
    float pointSize [[point_size]];
};

vertex VertexOut pointCloudVertex(
    const device float3* points [[buffer(0)]],
    constant Uniforms& uniforms [[buffer(1)]],
    uint vid [[vertex_id]]
) {
    VertexOut out;
    float4 world = float4(points[vid], 1.0);
    float4 view = uniforms.viewMatrix * world;
    out.position = uniforms.projectionMatrix * view;
    out.pointSize = 3.0;
    return out;
}

fragment float4 pointCloudFragment() {
    return float4(0.20, 0.85, 0.95, 1.0);
}
