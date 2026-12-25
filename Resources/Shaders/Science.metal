#include <metal_stdlib>
using namespace metal;

// Simulations for Cosmic Science. Layouts mirror ScienceRenderer.swift; only 16-byte fields are used.

vertex float4 scienceVertex(uint id [[vertex_id]]) {
    const float2 corner = float2((id << 1) & 2, id & 2);
    return float4(corner * 2.0 - 1.0, 0.0, 1.0);
}

// Up to four samples per pixel, spread like a turned square.
static float2 sampleOffset(uint index, uint count) {
    if (count < 2) return float2(0.0);
    const float2 offsets[4] = { float2(-0.125, -0.375), float2(0.375, -0.125), float2(-0.375, 0.125), float2(0.125, 0.375) };
    return offsets[index];
}

// MARK: Black hole

struct HoleUniforms {
    float4 viewport; // width, height, focal length (pixels), samples
    float4 place;    // direction from the hole to the observer; distance in GM/c²
    float4 right, up, forward;
    float4 options;  // 1 = bend light, 1 = disc, 1 = show the shift of its light, 1 = grid instead of stars
    float4 disc;     // inner and outer radius, greatest flux, temperature there (K)
};

// Page & Thorne 1974, as written by Luminet 1979. The same formula as BlackHole.discFlux.
static float discFlux(float radius) {
    float r = sqrt(radius), a = sqrt(3.0), b = sqrt(6.0);
    return max(0.0, (r - b + a / 2.0 * log((r + a) * (b - a) / ((r - a) * (b + a)))) / ((radius - 3.0) * pow(radius, 2.5)));
}

static float3 backgroundLight(float3 way, constant HoleUniforms &u, texture2d<float> sky) {
    float longitude = atan2(way.y, way.x), latitude = asin(clamp(way.z, -1.0, 1.0));
    if (u.options.w < 0.5) {
        constexpr sampler smooth(filter::linear, s_address::repeat, t_address::clamp_to_edge);
        return sky.sample(smooth, float2(0.5 - longitude / (2.0 * M_PI_F), 0.5 - latitude / M_PI_F), level(0.0)).rgb;
    }
    const float3 quarters[4] = { float3(0.05, 0.10, 0.24), float3(0.05, 0.19, 0.12), float3(0.22, 0.09, 0.06), float3(0.20, 0.16, 0.04) };
    float3 colour = quarters[uint(floor(longitude / (M_PI_F / 2.0)) + 2.0) % 4] * (latitude > 0.0 ? 1.0 : 0.55);
    float step = M_PI_F / 18.0;
    float toParallel = abs(latitude - round(latitude / step) * step), toMeridian = abs(longitude - round(longitude / step) * step) * cos(latitude);
    float line = 1.0 - smoothstep(0.004, 0.010, min(toParallel, toMeridian));
    return mix(colour, float3(0.55), line * 0.7);
}

// Follows one line of sight backwards: u″ = 3u² - u, where u is 1/radius and the angle runs around the hole.
// The same steps as LightPath in Swift.
static float3 traceLight(float3 way, constant HoleUniforms &u, texture2d<float> sky, texture2d<float> warmth) {
    bool bends = u.options.x > 0.5;
    float3 outward = u.place.xyz;
    float radius = u.place.w, along = dot(way, outward);
    float3 sideways = way - along * outward;
    float across = length(sideways);
    if (across < 1e-5) { sideways = normalize(cross(outward, float3(0.31, 0.52, 0.80))); across = 1e-5; } else sideways /= across;
    float factor = bends ? sqrt(1.0 - 2.0 / radius) : 1.0;

    float inverse = 1.0 / radius, slope = -inverse * factor * along / across, angle = 0.0;
    float pull = bends ? 3.0 : 0.0;
    float impact = across * radius / factor;
    // Where the path crosses the plane of the disc, once every half turn.
    float crossing = atan2(-outward.z, sideways.z);
    if (crossing <= 0.0) crossing += M_PI_F;
    const float h = 0.04;
    for (uint i = 0; i < 400; i++) {
        bool leaves = slope < 0.0 && inverse + h * slope <= 0.0;
        float k1 = pull * inverse * inverse - inverse;
        float a = inverse + h / 2.0 * slope, k2 = pull * a * a - a;
        float b = a + h * h / 4.0 * k1, k3 = pull * b * b - b;
        float c = inverse + h * slope + h * h / 2.0 * k2, k4 = pull * c * c - c;
        float next = inverse + h * slope + h * h / 6.0 * (k1 + k2 + k3), nextSlope = slope + h / 6.0 * (k1 + 2.0 * k2 + 2.0 * k3 + k4);
        if (u.options.y > 0.5 && crossing <= angle + h) {
            // A cubic through both ends of the step.
            float t = (crossing - angle) / h, s = 1.0 - t;
            float there = inverse * (1.0 + 2.0 * t) * s * s + h * slope * t * s * s + next * t * t * (3.0 - 2.0 * t) - h * nextSlope * t * t * s;
            float r = 1.0 / there;
            if (there > 0.0 && r > u.disc.x && r < u.disc.y) {
                float flux = discFlux(r) / u.disc.z, shift = 1.0;
                if (u.options.z > 0.5) {
                    // The gas moves on a circular orbit; approaching gas looks bluer and brighter.
                    float turning = -impact * cross(outward, sideways).z;
                    float speed = pow(r, -1.5);
                    shift = sqrt(1.0 - 3.0 / r) / (1.0 - speed * turning) / sqrt(1.0 - 2.0 / radius);
                }
                float temperature = u.disc.w * pow(flux, 0.25) * shift;
                constexpr sampler smooth(filter::linear, address::clamp_to_edge);
                float3 colour = warmth.sample(smooth, float2((temperature - 1000.0) / 29000.0, 0.5), level(0.0)).rgb;
                float edge = smoothstep(u.disc.x, u.disc.x + 0.3, r) * (1.0 - smoothstep(u.disc.y - 2.0, u.disc.y, r));
                return colour * (1.0 - exp(-2.2 * flux * pow(shift, 4.0))) * edge;
            }
            crossing += M_PI_F;
        }
        if (leaves) {
            float final_angle = angle + atan2(inverse, -slope);
            return backgroundLight(cos(final_angle) * outward + sin(final_angle) * sideways, u, sky);
        }
        if (next >= 0.5) return float3(0.0);
        inverse = next;
        slope = nextSlope;
        angle += h;
    }
    return float3(0.0);
}

fragment float4 holeFragment(float4 position [[position]], constant HoleUniforms &u [[buffer(0)]],
                             texture2d<float> sky [[texture(0)]], texture2d<float> warmth [[texture(1)]]) {
    uint samples = uint(u.viewport.w);
    float3 light = float3(0.0);
    for (uint i = 0; i < samples; i++) {
        float2 pixel = position.xy + sampleOffset(i, samples) - u.viewport.xy / 2.0;
        float3 way = normalize((pixel.x * u.right.xyz - pixel.y * u.up.xyz) / u.viewport.z + u.forward.xyz);
        light += traceLight(way, u, sky, warmth);
    }
    return float4(light / float(samples), 1.0);
}

// MARK: Gravitational lens

struct LensUniforms {
    float4 viewport; // width, height, pixels per Einstein radius, pixels per point
    float4 lens;     // 0 = point, 1 = galaxy; axis ratio; 1 = bend light; 1 = show the lens itself
    float4 source;   // x right, y up, size (Einstein radii); 0 = galaxy, 1 = star
    float4 options;  // 1 = show the Einstein radius, 1 = mark the true place
};

// The same formulas as GravitationalLens.deflection.
static float2 lensDeflection(float2 place, constant LensUniforms &u) {
    float distance = length(place);
    if (u.lens.z < 0.5 || distance < 1e-6) return float2(0.0);
    float2 way = place / distance;
    if (u.lens.x < 0.5) return way / distance;
    float q = u.lens.y;
    if (q > 0.999) return way;
    float f = sqrt(1.0 - q * q);
    return sqrt(q) / f * float2(asinh(f / q * way.x), asin(f * way.y));
}

// An invented source: a tilted spiral galaxy, or a star as an evenly bright disc.
static float3 sourceLight(float2 place, constant LensUniforms &u) {
    float2 p = (place - u.source.xy) / u.source.z;
    if (u.source.w > 0.5) {
        // Limited, because next to the lens neighbouring pixels see places far apart and would glow.
        float edge = clamp(fwidth(length(p)), 1e-3, 0.5);
        return float3(1.0, 0.86, 0.62) * (1.0 - smoothstep(1.0 - edge, 1.0 + edge, length(p)));
    }
    float2 disc = float2(dot(p, float2(0.82, 0.57)), dot(p, float2(-0.57, 0.82)) / 0.62);
    float r = length(disc);
    if (r > 6.0) return float3(0.0);
    float arms = 0.5 + 0.5 * cos(2.0 * atan2(disc.y, disc.x) - 5.0 * log(r + 0.15));
    float3 light = float3(0.22, 0.42, 1.0) * exp(-r / 0.75) * (0.35 + 1.3 * arms * smoothstep(0.2, 0.9, r));
    return light + float3(1.0, 0.72, 0.42) * 1.1 * exp(-r * r / 0.07);
}

fragment float4 lensFragment(float4 position [[position]], constant LensUniforms &u [[buffer(0)]]) {
    float3 light = float3(0.0);
    float2 middle = float2(0.0);
    for (uint i = 0; i < 4; i++) {
        float2 pixel = position.xy + sampleOffset(i, 4) - u.viewport.xy / 2.0;
        float2 place = float2(pixel.x, -pixel.y) / u.viewport.z;
        middle += place / 4.0;
        light += sourceLight(place - lensDeflection(place, u), u) / 4.0;
    }
    if (u.lens.w > 0.5) {
        if (u.lens.x > 0.5) {
            float r = length(float2(middle.x / sqrt(u.lens.y), middle.y * sqrt(u.lens.y)));
            light += float3(1.0, 0.62, 0.30) * 0.75 * exp(-3.2 * pow(r / 0.35, 0.5));
        } else {
            // Drawn as a point: its true size would be far too small to see.
            light += float3(1.0, 0.45, 0.25) * (1.0 - smoothstep(2.0, 3.0, length(middle) * u.viewport.z / u.viewport.w));
        }
    }
    light = 1.0 - exp(-1.6 * light) + float3(0.0012, 0.0018, 0.004);
    float line = u.viewport.w / u.viewport.z; // one point
    if (u.options.x > 0.5) {
        float dashes = smoothstep(-0.2, 0.2, sin(atan2(middle.y, middle.x) * 48.0));
        light = mix(light, float3(0.25, 0.55, 1.0), 0.75 * dashes * (1.0 - smoothstep(0.5, 1.2, abs(length(middle) - 1.0) / line)));
    }
    if (u.options.y > 0.5) {
        float2 off = abs(middle - u.source.xy) / line;
        float cross_ = (1.0 - smoothstep(0.5, 1.2, min(off.x, off.y))) * (max(off.x, off.y) < 8.0 ? 1.0 : 0.0);
        light = mix(light, float3(0.35, 1.0, 0.55), cross_);
    }
    return float4(light, 1.0);
}
