#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float4x4 viewMatrix;
    float4x4 projectionMatrix;
};

struct PointIn {
    float3 position;
    float3 color;
};

struct VertexOut {
    float4 position [[position]];
    float3 color;
    float pointSize [[point_size]];
};

vertex VertexOut pointCloudVertex(
    const device PointIn* points [[buffer(0)]],
    constant Uniforms& uniforms [[buffer(1)]],
    uint vid [[vertex_id]]
) {
    VertexOut out;
    float4 world = float4(points[vid].position, 1.0);
    float4 view = uniforms.viewMatrix * world;
    out.position = uniforms.projectionMatrix * view;
    out.color = points[vid].color;
    out.pointSize = 3.0;
    return out;
}

fragment float4 pointCloudFragment(VertexOut in [[stage_in]]) {
    return float4(in.color, 1.0);
}
