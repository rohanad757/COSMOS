#include <metal_stdlib>
using namespace metal;

// Layouts mirror SkyRenderer.swift. Only 16-byte fields are used, so Swift and Metal agree on the offsets.
//
// "Frame" is the sky being shown: x north, y west, z up with a location, or the equator of date without one.
// "View" is x right, y up, z towards the middle of the picture. The projection is stereographic.

struct Uniforms {
    float4x4 fromICRS;      // ICRS to frame
    float4x4 toView;        // frame to view
    float4x4 toEquatorial;  // frame to equator of date
    float4 viewport;        // width, height, 2 x focal length, pixels per point; all in pixels
    float4 sky;             // faintest magnitude, 1 = refract, 1 = hide what is below the horizon, unused
    float4 grid;            // frame grid step, equatorial grid step (degrees, 0 = off), ground opacity, 1 = horizon line
};

struct Sprite { float4 centre; float4 colour; float4 light; }; // centre: x, y, radius (pixels), kind

// Extra altitude from a standard atmosphere, in radians. Same formula as HorizontalCoordinates.refractedAltitude.
static float refraction(float altitude) {
    float degrees = altitude * 180.0 / M_PI_F;
    float visible = max(degrees, -1.0);
    float argument = (visible + 10.3 / (visible + 5.11)) * M_PI_F / 180.0;
    return max(0.0, 1.02 / tan(argument)) / 60.0 * clamp((degrees + 5.0) / 4.0, 0.0, 1.0) * M_PI_F / 180.0;
}

static float altitudeOf(float3 direction) { return atan2(direction.z, length(direction.xy)); }

static float3 raise(float3 direction, float angle) {
    float across = length(direction.xy);
    if (across < 1e-6) return direction;
    float altitude = atan2(direction.z, across) + angle;
    return float3(direction.xy / across * cos(altitude), sin(altitude));
}

// MARK: Background, grids and ground

vertex float4 fullScreenVertex(uint id [[vertex_id]]) {
    const float2 corner = float2((id << 1) & 2, id & 2);
    return float4(corner * 2.0 - 1.0, 0.0, 1.0);
}

static float3 frameDirection(float2 pixel, constant Uniforms &u) {
    float2 p = float2(pixel.x - u.viewport.x / 2.0, u.viewport.y / 2.0 - pixel.y) / u.viewport.z;
    float r = dot(p, p);
    float3 view = float3(2.0 * p, 1.0 - r) / (1.0 + r);
    return (transpose(u.toView) * float4(view, 0.0)).xyz;
}

// The angle one pixel covers, in radians. Stereographic projection keeps it equal in all directions.
static float pixelAngle(float2 pixel, constant Uniforms &u) {
    float2 p = (pixel - u.viewport.xy / 2.0) / u.viewport.z;
    return 2.0 / u.viewport.z / (1.0 + dot(p, p));
}

static float gridLine(float3 direction, float step, float pixel) {
    float across = length(direction.xy);
    float s = step * M_PI_F / 180.0;
    float latitude = atan2(direction.z, across), longitude = atan2(direction.y, direction.x);
    float toParallel = abs(latitude - round(latitude / s) * s) / pixel;
    float toMeridian = abs(longitude - round(longitude / s) * s) * across / pixel;
    // Meridians bunch up at the poles, so fade them there.
    float meridian = (1.0 - smoothstep(0.4, 1.4, toMeridian)) * smoothstep(4.0, 24.0, s * across / pixel);
    return max(1.0 - smoothstep(0.4, 1.4, toParallel), meridian);
}

fragment float4 backgroundFragment(float4 position [[position]], constant Uniforms &u [[buffer(0)]]) {
    float3 direction = frameDirection(position.xy, u);
    float pixel = pixelAngle(position.xy, u);
    float3 colour = float3(0.0016, 0.0025, 0.0062);
    if (u.grid.x > 0.0) colour += float3(0.030, 0.050, 0.045) * gridLine(direction, u.grid.x, pixel);
    if (u.grid.y > 0.0) {
        float3 geometric = direction;
        if (u.sky.y > 0.0) {
            float altitude = altitudeOf(direction);
            geometric = raise(direction, -refraction(altitude - refraction(altitude)));
        }
        colour += float3(0.022, 0.045, 0.100) * gridLine((u.toEquatorial * float4(geometric, 0.0)).xyz, u.grid.y, pixel);
    }
    return float4(colour, 1.0);
}

fragment float4 groundFragment(float4 position [[position]], constant Uniforms &u [[buffer(0)]]) {
    float altitude = altitudeOf(frameDirection(position.xy, u)) / pixelAngle(position.xy, u);
    float ground = u.grid.z * (1.0 - smoothstep(-0.7, 0.7, altitude));
    float line = u.grid.w * (1.0 - smoothstep(0.5, 1.6, abs(altitude)));
    float3 colour = mix(float3(0.0045, 0.0050, 0.0050), float3(0.10, 0.13, 0.11), line);
    return float4(colour, max(ground, line));
}

// MARK: Stars

static float2 quadCorner(uint id) { return float2(id & 1, id >> 1) * 2.0 - 1.0; }

static float4 clip(float2 pixel, constant Uniforms &u) {
    return float4(pixel.x / u.viewport.x * 2.0 - 1.0, 1.0 - pixel.y / u.viewport.y * 2.0, 0.0, 1.0);
}

struct StarOut {
    float4 position [[position]];
    float2 offset; // pixels from the centre
    float3 colour [[flat]];
    float2 shape [[flat]]; // core radius in pixels, strength
};

// Small squares rather than point primitives, whose centres the GPU rounds to half pixels.
vertex StarOut starVertex(uint corner [[vertex_id]], uint id [[instance_id]], constant float3 *directions [[buffer(1)]],
                          constant float4 *appearance [[buffer(2)]], constant Uniforms &u [[buffer(0)]]) {
    StarOut out;
    out.position = float4(0.0, 0.0, -1.0, 1.0); // outside the picture unless set below
    out.offset = float2(0.0);
    out.colour = appearance[id].rgb;
    out.shape = float2(0.0);

    float3 direction = (u.fromICRS * float4(directions[id], 0.0)).xyz;
    if (u.sky.y > 0.0) direction = raise(direction, refraction(altitudeOf(direction)));
    if (u.sky.z > 0.0 && direction.z < 0.0) return out;
    float3 view = (u.toView * float4(direction, 0.0)).xyz;
    if (view.z < -0.8) return out;

    float above = u.sky.x - appearance[id].a;
    if (above <= 0.0) return out;
    float radius = min(0.55 + 0.34 * above, 4.5) * u.viewport.w;
    out.offset = quadCorner(corner) * (radius * 3.0 + 1.0);
    float2 centre = view.xy / (1.0 + view.z) * u.viewport.z;
    out.position = float4((centre + out.offset) / (u.viewport.xy / 2.0), 0.0, 1.0);
    out.shape = float2(radius, smoothstep(0.0, 1.5, above));
    return out;
}

static float glow(float distance, float radius) {
    float core = 1.0 - smoothstep(radius - 0.7, radius + 0.7, distance);
    float halo = 0.16 * exp(-2.2 * distance / radius) * (1.0 - smoothstep(radius * 2.4, radius * 3.0, distance));
    return max(core, halo);
}

fragment float4 starFragment(StarOut in [[stage_in]]) {
    float light = glow(length(in.offset), in.shape.x) * in.shape.y;
    return float4(in.colour * light, light);
}

// MARK: Sun, Moon, planets and the selection ring

struct SpriteOut {
    float4 position [[position]];
    float2 offset;
    float4 colour [[flat]];
    float4 light [[flat]];
    float2 shape [[flat]]; // radius in pixels, kind
};

vertex SpriteOut spriteVertex(uint id [[vertex_id]], constant Sprite &s [[buffer(1)]], constant Uniforms &u [[buffer(0)]]) {
    float reach = s.centre.z * (s.centre.w < 2.0 ? 3.0 : 1.0) + 2.0 * u.viewport.w;
    float2 offset = quadCorner(id) * reach;
    return { clip(s.centre.xy + float2(offset.x, -offset.y), u), offset, s.colour, s.light, float2(s.centre.z, s.centre.w) };
}

// Kinds: 0 a point of light, 1 the Sun, 2 a body lit by the Sun, 3 a ring.
fragment float4 spriteFragment(SpriteOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float distance = length(in.offset), radius = in.shape.x;
    float edge = 1.0 - smoothstep(radius - 0.7, radius + 0.7, distance);
    if (in.shape.y < 2.0) {
        float light = glow(distance, radius);
        return float4(in.colour.rgb * light, light);
    }
    if (in.shape.y < 3.0) {
        float2 p = in.offset / radius;
        float3 normal = float3(p, sqrt(max(0.0, 1.0 - dot(p, p))));
        float lit = smoothstep(-0.02, 0.06, dot(normal, in.light.xyz)) * (0.55 + 0.45 * max(0.0, dot(normal, in.light.xyz)));
        return float4(in.colour.rgb * (0.012 + lit), 1.0) * edge;
    }
    float ring = (1.0 - smoothstep(0.4, 1.4, abs(distance - radius) / u.viewport.w)) * in.colour.a;
    return float4(in.colour.rgb * ring, ring);
}

// MARK: Labels

struct LabelOut { float4 position [[position]]; float2 texture; float4 colour [[flat]]; };

vertex LabelOut labelVertex(uint id [[vertex_id]], constant float4 *label [[buffer(1)]], constant Uniforms &u [[buffer(0)]]) {
    float2 corner = float2(id & 1, id >> 1); // label[0]: x, y, width, height in pixels
    return { clip(label[0].xy + corner * label[0].zw, u), corner, label[1] };
}

fragment float4 labelFragment(LabelOut in [[stage_in]], texture2d<float> text [[texture(0)]]) {
    constexpr sampler smooth(filter::linear);
    return in.colour * text.sample(smooth, in.texture).r;
}

// MARK: Constellation lines and borders

struct LineOut {
    float4 position [[position]];
    float across; // pixels from the middle of the line
    float4 colour [[flat]];
};

// Each instance is one piece of line between two directions. Refraction bends it as it bends the stars.
vertex LineOut lineVertex(uint id [[vertex_id]], uint piece [[instance_id]], constant float3 *ends [[buffer(1)]],
                          constant float4 &colour [[buffer(2)]], constant Uniforms &u [[buffer(0)]]) {
    LineOut out = { float4(0.0, 0.0, -1.0, 1.0), 0.0, colour };
    float2 pixel[2];
    for (uint end = 0; end < 2; end++) {
        float3 direction = (u.fromICRS * float4(ends[piece * 2 + end], 0.0)).xyz;
        if (u.sky.y > 0.0) direction = raise(direction, refraction(altitudeOf(direction)));
        float3 view = (u.toView * float4(direction, 0.0)).xyz;
        if (view.z < -0.8) return out;
        pixel[end] = view.xy / (1.0 + view.z) * u.viewport.z;
    }
    float2 along = pixel[1] - pixel[0];
    float size = length(along);
    if (size < 1e-4) return out;
    float2 corner = quadCorner(id);
    out.across = corner.y * (u.viewport.w + 1.0);
    float2 point = pixel[corner.x > 0.0 ? 1 : 0] + float2(-along.y, along.x) / size * out.across;
    out.position = float4(point / (u.viewport.xy / 2.0), 0.0, 1.0);
    return out;
}

fragment float4 lineFragment(LineOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float half_width = 0.5 * u.viewport.w;
    float cover = (1.0 - smoothstep(half_width - 0.5, half_width + 0.5, abs(in.across))) * in.colour.a;
    return float4(in.colour.rgb * cover, cover);
}

// MARK: Galaxies, nebulae and star clusters

struct Mark { float4 place; float4 style; float4 colour; }; // place: x, y, semi-major, semi-minor (pixels); style: angle, kind

struct MarkOut {
    float4 position [[position]];
    float2 offset; // pixels along the major and minor axis
    float2 axes [[flat]];
    float kind [[flat]];
    float4 colour [[flat]];
};

vertex MarkOut markVertex(uint id [[vertex_id]], uint index [[instance_id]], constant Mark *marks [[buffer(1)]], constant Uniforms &u [[buffer(0)]]) {
    Mark m = marks[index];
    float2 offset = quadCorner(id) * (m.place.zw + 7.0 * u.viewport.w);
    float s = sin(m.style.x), c = cos(m.style.x);
    float2 turned = float2(offset.x * c - offset.y * s, offset.x * s + offset.y * c); // y up
    return { clip(m.place.xy + float2(turned.x, -turned.y), u), offset, m.place.zw, m.style.y, m.colour };
}

// Kinds: 0 outline, 1 dashed outline, 2 outline with a cross inside, 3 outline with four ticks outside.
fragment float4 markFragment(MarkOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float2 p = in.offset, q = p / in.axes;
    float f = length(q), slope = length(q / in.axes);
    float distance = f * (f - 1.0) / max(slope, 1e-6); // to the ellipse, in pixels; accurate near it
    float thin = u.viewport.w;
    float light = 1.0 - smoothstep(0.4, 1.4, abs(distance) / thin);
    if (in.kind == 1.0) {
        float dashes = clamp(round((in.axes.x + in.axes.y) * M_PI_F / (9.0 * thin)), 6.0, 240.0);
        light *= smoothstep(-0.25, 0.25, sin(atan2(q.y, q.x) * dashes));
    }
    float2 toAxis = 1.0 - smoothstep(0.4, 1.4, abs(p.yx) / thin);
    if (in.kind == 2.0 && f < 1.0) light = max(light, max(toAxis.x, toAxis.y));
    if (in.kind == 3.0 && f > 1.0 && distance < 5.0 * thin) light = max(light, max(toAxis.x, toAxis.y));
    light *= in.colour.a;
    return float4(in.colour.rgb * light, light);
}

// MARK: Telescope pictures

constant uint pictureSquares = 16; // SkyScene.pictureSquares

struct PictureOut { float4 position [[position]]; float2 texture; };

// The corners of the squares move exactly as stars there would, so the picture stays in place among them.
vertex PictureOut pictureVertex(uint id [[vertex_id]], constant float3 *corners [[buffer(1)]], constant Uniforms &u [[buffer(0)]]) {
    float3 direction = (u.fromICRS * float4(corners[id], 0.0)).xyz;
    if (u.sky.y > 0.0) direction = raise(direction, refraction(altitudeOf(direction)));
    float3 view = (u.toView * float4(direction, 0.0)).xyz;
    float2 pixel = view.xy / max(0.1, 1.0 + view.z) * u.viewport.z;
    float2 place = float2(id % (pictureSquares + 1), id / (pictureSquares + 1)) / float(pictureSquares);
    return { float4(pixel / (u.viewport.xy / 2.0), 0.0, 1.0), place };
}

// Unchanged colours. Only the outer 3 % fades out, so that no hard edge looks like part of the sky.
fragment float4 pictureFragment(PictureOut in [[stage_in]], constant float4 &opacity [[buffer(1)]], texture2d<float> picture [[texture(0)]]) {
    constexpr sampler smooth(filter::linear, mip_filter::linear, max_anisotropy(4));
    float2 toEdge = min(in.texture, 1.0 - in.texture);
    float cover = opacity.x * smoothstep(0.0, 0.03, min(toEdge.x, toEdge.y));
    return float4(picture.sample(smooth, in.texture).rgb * cover, cover);
}
