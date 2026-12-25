#include <metal_stdlib>
using namespace metal;

// Covers the whole target with one triangle in a known colour. MetalContext.runSelfTest reads it back.
vertex float4 selfTestVertex(uint id [[vertex_id]]) {
    const float2 corner = float2((id << 1) & 2, id & 2);
    return float4(corner * 2.0 - 1.0, 0.0, 1.0);
}

fragment float4 selfTestFragment() {
    return float4(1.0, 0.0, 0.0, 1.0);
}
