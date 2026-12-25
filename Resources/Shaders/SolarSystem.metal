#include <metal_stdlib>
using namespace metal;

// Layouts mirror SolarSystemRenderer.swift. Only 16-byte fields are used, so Swift and Metal agree on the offsets.
//
// Everything is relative to the camera, in kilometres on ICRS axes. "View" is x right, y up, z forward.
// Depth is 1 km / distance along z, so larger is nearer.

struct Uniforms {
    float4x4 toView;
    float4 viewport; // width, height, focal length, pixels per point; all in pixels
    float4 sky;      // faintest magnitude
    float4 ship;     // light-years from the Sun on ICRS axes; w: strength of stars at unknown distances
};

struct Body {
    float4x4 toFixed; // ICRS to the body's own axes
    float4 bounds;    // left, top, right, bottom in pixels
    float4 centre;    // from the camera, km; w: equatorial radius
    float4 colour;    // w: 1 for the Sun
    float4 light;     // direction to the Sun; w: the Sun's angular radius
    float4 caster;    // what may cover the Sun: from the centre, in radii; w: its radius
    float4 shape;     // polar / equatorial radius, grid step in degrees, number of rings, distance along the view axis
    float4 surface;   // 1 if there is a map, longitude of its middle in turns, 1 if its latitudes are planetographic, 1 for blue air
};

static float2 quadCorner(uint id) { return float2(id & 1, id >> 1); }

static float2 toClip(float2 pixel, constant Uniforms &u) {
    return float2(pixel.x / u.viewport.x * 2.0 - 1.0, 1.0 - pixel.y / u.viewport.y * 2.0);
}

static float glow(float distance, float radius) {
    float core = 1.0 - smoothstep(radius - 0.7, radius + 0.7, distance);
    float halo = 0.16 * exp(-2.2 * distance / radius) * (1.0 - smoothstep(radius * 2.4, radius * 3.0, distance));
    return max(core, halo);
}

// MARK: Stars

struct StarOut {
    float4 position [[position]];
    float2 offset;
    float3 colour [[flat]];
    float2 shape [[flat]]; // core radius in pixels, strength
};

vertex StarOut backgroundStarVertex(uint corner [[vertex_id]], uint id [[instance_id]], constant float3 *directions [[buffer(1)]],
                                    constant float4 *appearance [[buffer(2)]], constant float *distances [[buffer(3)]],
                                    constant Uniforms &u [[buffer(0)]]) {
    StarOut out = { float4(0.0, 0.0, -1.0, 1.0), float2(0.0), appearance[id].rgb, float2(0.0) };
    float3 direction = directions[id];
    float magnitude = appearance[id].a, strength = 1.0, distance = distances[id];
    if (distance <= 0.0) {
        strength = u.ship.w;
    } else if (any(u.ship.xyz != 0.0)) {
        // Seen from elsewhere, a star stands elsewhere in the sky and is brighter or fainter.
        float3 there = direction * distance - u.ship.xyz;
        float away = max(length(there), 1e-6);
        direction = there / away;
        magnitude += 5.0 * log10(away / distance);
    }
    float above = u.sky.x - magnitude;
    float3 view = (u.toView * float4(direction, 0.0)).xyz;
    if (above <= 0.0 || view.z < 0.05) return out;
    float radius = min(0.45 + 0.26 * above, 3.0) * u.viewport.w;
    out.offset = (quadCorner(corner) * 2.0 - 1.0) * (radius * 3.0 + 1.0);
    out.position = float4((view.xy / view.z * u.viewport.z + out.offset) / (u.viewport.xy / 2.0), 0.0, 1.0);
    out.shape = float2(radius, 0.75 * smoothstep(0.0, 1.5, above) * strength);
    return out;
}

fragment float4 backgroundStarFragment(StarOut in [[stage_in]]) {
    float light = glow(length(in.offset), in.shape.x) * in.shape.y;
    return float4(in.colour * light, light);
}

// MARK: Bodies

struct BodyOut { float4 position [[position]]; };
struct Shaded { float4 colour [[color(0)]]; float depth [[depth(any)]]; };

vertex BodyOut bodyVertex(uint id [[vertex_id]], constant Body &b [[buffer(1)]], constant Uniforms &u [[buffer(0)]]) {
    return { float4(toClip(mix(b.bounds.xy, b.bounds.zw, quadCorner(id)), u), 0.5, 1.0) };
}

// The part of the Sun's disc that a ball leaves uncovered. Angles in radians.
static float uncovered(float separation, float ball, float sun) {
    if (separation >= ball + sun) return 1.0;
    if (separation <= abs(ball - sun)) return ball >= sun ? 0.0 : 1.0 - ball * ball / (sun * sun);
    float d = separation, a = sun, c = ball;
    float x = acos(clamp((d * d + a * a - c * c) / (2.0 * d * a), -1.0, 1.0));
    float y = acos(clamp((d * d + c * c - a * a) / (2.0 * d * c), -1.0, 1.0));
    float lens = a * a * (x - 0.5 * sin(2.0 * x)) + c * c * (y - 0.5 * sin(2.0 * y));
    return clamp(1.0 - lens / (M_PI_F * a * a), 0.0, 1.0);
}

// Optical depth of the rings at a distance from the centre, softened over one pixel.
static float ringDepth(float radius, float softness, constant Body &b, constant float4 *rings) {
    float depth = 0.0, s = max(softness, 1e-5);
    for (int i = 0; i < int(b.shape.z); i++) {
        depth += rings[i].z * saturate((radius - rings[i].x) / s + 0.5) * saturate((rings[i].y - radius) / s + 0.5);
    }
    return depth;
}

static float gridLine(float3 q, float step, float pixel) {
    // Longitude and planetographic latitude, from the direction of "up". Lines are one point wide and fade where they crowd together.
    float across = length(q.xy), s = step * M_PI_F / 180.0;
    float latitude = atan2(q.z, across), longitude = atan2(q.y, q.x);
    float toParallel = abs(latitude - round(latitude / s) * s) / pixel;
    float toMeridian = abs(longitude - round(longitude / s) * s) * across / pixel;
    float line = max(1.0 - smoothstep(0.4, 1.4, toParallel), (1.0 - smoothstep(0.4, 1.4, toMeridian)) * smoothstep(4.0, 24.0, s * across / pixel));
    // The equator and the prime meridian are stronger.
    float strong = max(1.0 - smoothstep(0.8, 1.8, abs(latitude) / pixel), longitude > -1.0 && longitude < 1.0 ? 1.0 - smoothstep(0.8, 1.8, abs(longitude) * across / pixel) : 0.0);
    return max(line * 0.5, strong);
}

// The colour of the map at a point. Longitude and latitude follow the IAU's axes for the body.
static float3 surfaceColour(float3 place, float3 normal, float pixel, constant Body &b, texture2d<float> map) {
    constexpr sampler smooth(filter::linear, mip_filter::linear, s_address::repeat, t_address::clamp_to_edge, max_anisotropy(8));
    float3 up = b.surface.z > 0.5 ? normal : place;
    float across = length(up.xy);
    float2 uv = float2(atan2(place.y, place.x) / (2.0 * M_PI_F) + 0.5 - b.surface.y, 0.5 - atan2(up.z, across) / M_PI_F);
    // The size of a pixel on the map is calculated and not left to the GPU, which would see a jump where the map's edges meet.
    float wide = pixel / (2.0 * M_PI_F * max(across / length(up), 0.001)), high = pixel / M_PI_F;
    return map.sample(smooth, uv, gradient2d(float2(min(wide, 0.5), 0.0), float2(0.0, high))).rgb;
}

fragment Shaded bodyFragment(BodyOut in [[stage_in]], constant Uniforms &u [[buffer(0)]], constant Body &b [[buffer(1)]],
                             constant float4 *rings [[buffer(2)]], texture2d<float> map [[texture(0)]]) {
    float2 p = float2(in.position.x - u.viewport.x / 2.0, u.viewport.y / 2.0 - in.position.y) / u.viewport.z;
    float3 ray = float3(p, 1.0);                          // z = 1, so a multiple of it is a depth
    float3 sight = (transpose(u.toView) * float4(ray, 0.0)).xyz;
    float3x3 toFixed = float3x3(b.toFixed[0].xyz, b.toFixed[1].xyz, b.toFixed[2].xyz);
    float polar = b.shape.x;
    float3 squash = float3(1.0, 1.0, polar);

    // In "ball" space the body is a ball of radius 1; "true" space keeps its flattening. Both are in equatorial radii.
    float3 eye = toFixed * (-b.centre.xyz / b.centre.w), way = toFixed * sight;
    float3 ballEye = eye / squash, ballWay = way / squash;
    float speed = length(ballWay);
    float3 along = ballWay / speed;
    float toMiddle = -dot(ballEye, along);
    float3 nearest = ballEye + along * toMiddle;          // more exact than b * b - c when the camera is far away
    float miss = length(nearest);
    float distance = length(ballEye);
    float pixel = max(distance, 1.0) / u.viewport.z;      // one pixel at the outline, in radii

    float3 light = toFixed * b.light.xyz;
    bool isSun = b.colour.w > 0.5;
    float cover = toMiddle > 0.0 ? saturate((1.0 - miss) / pixel + 0.5) : 0.0;
    float hit = 1e30;
    float4 colour = float4(0.0);
    if (cover > 0.0) {
        float back = sqrt(max(0.0, 1.0 - miss * miss));
        hit = (toMiddle - back) / speed;
        float3 q = normalize(ballEye + ballWay * hit), place = q * squash;
        float3 normal = normalize(q / squash);
        float facing = max(0.0, -dot(normal, normalize(way)));
        float detail = max(length(eye + way * hit), 1e-6) / u.viewport.z * u.viewport.w;
        float3 shade, base = b.colour.rgb;
        if (isSun) {
            shade = b.colour.rgb * float3(1.0 - 0.45 * (1.0 - facing), 1.0 - 0.55 * (1.0 - facing), 1.0 - 0.75 * (1.0 - facing)); // the Sun's disc is darker towards the edge
        } else {
            float height = dot(normal, light);
            float lit = max(0.0, height);
            if (b.caster.w > 0.0) {
                float3 toCaster = toFixed * b.caster.xyz - place;
                float far = length(toCaster), angle = asin(min(1.0, b.caster.w / far));
                float3 between = toCaster / far - light;
                if (dot(toCaster, light) > 0.0) lit *= uncovered(2.0 * asin(min(1.0, length(between) / 2.0)), angle, b.light.w);
            }
            if (b.shape.z > 0.0 && place.z * light.z < 0.0) { // the rings lie between here and the Sun
                float3 crossing = place - light * (place.z / light.z);
                lit *= exp(-ringDepth(length(crossing.xy), detail * 2.0, b, rings) / max(abs(light.z), 0.02));
            }
            bool isMapped = b.surface.x > 0.5;
            base = isMapped ? surfaceColour(place, normal, detail / u.viewport.w / sqrt(max(facing, 0.05)), b, map) : base;
            shade = base * (0.008 + 0.95 * lit);
            if (isMapped && b.surface.w > 0.5) {
                // Light scattered by the air, stronger where the line of sight passes through more of it. A simple approximation.
                float air = (1.0 - exp(-0.2 / max(facing, 0.05))) / (1.0 - exp(-0.2));
                shade += float3(0.007, 0.022, 0.065) * air * (0.03 + lit);
            }
        }
        if (b.shape.y > 0.0) {
            // Shown at the same strength on the night side, so it can be read there too.
            // Lines on a map are light, because maps have dark parts; on a plain body they are dark.
            float3 line = isSun ? base * 0.45 : b.surface.x > 0.5 ? mix(shade, float3(0.35, 0.45, 0.60), 0.45) : base * 0.09 + shade * 0.25 + 0.01;
            shade = mix(shade, line, gridLine(normal, b.shape.y, detail / max(facing, 0.45)) * 0.9);
        }
        colour = float4(shade, 1.0) * cover;
    }
    float depth = cover > 0.5 ? 1.0 / hit / b.centre.w : 0.0;

    if (isSun && cover < 1.0 && toMiddle > 0.0) {
        float outside = max(0.0, miss - 1.0);
        colour.rgb += b.colour.rgb * float3(0.42, 0.27, 0.13) * exp(-5.0 * outside) * saturate((3.0 - miss) / 0.8) * (1.0 - cover); // light added, nothing hidden
    }

    if (b.shape.z > 0.0 && abs(way.z) > 1e-7) {
        float crossing = -eye.z / way.z;                  // where the line of sight meets the plane of the rings
        if (crossing > 0.0) {
            float3 place = eye + way * crossing;
            float slope = max(abs(normalize(way).z), 0.01);
            float softness = length(way) * crossing / u.viewport.z / slope;
            float optical = ringDepth(length(place.xy), min(softness, 0.2), b, rings);
            if (optical > 0.0) {
                float hidden = 1.0 - exp(-optical / slope);
                float sunSlope = max(abs(light.z), 0.02);
                // Lit side: light reflected by the particles. Other side: what filters through.
                bool sameSide = eye.z * light.z > 0.0;
                float bright = sameSide ? (1.0 - exp(-optical * (1.0 / slope + 1.0 / sunSlope))) * 0.9
                                        : 0.7 * optical * exp(-optical / sunSlope) + 0.015;
                // The planet's shadow. Half shadow is ignored; at Saturn's distance the Sun is a twentieth of a degree wide.
                float3 q = place / squash, l = normalize(light / squash);
                float toShadow = dot(q, l);
                if (toShadow < 0.0) bright *= smoothstep(1.0 - 0.003, 1.0 + 0.003, length(q - l * toShadow));
                float4 ring = float4(b.colour.rgb * float3(0.92, 0.88, 0.86) * bright * hidden, hidden);
                if (crossing < hit) {
                    colour = ring + colour * (1.0 - ring.a);
                    if (hidden > 0.5) depth = max(depth, 1.0 / crossing / b.centre.w);
                } else {
                    colour = colour + ring * (1.0 - colour.a);
                    if (cover <= 0.5 && hidden > 0.5) depth = 1.0 / crossing / b.centre.w;
                }
            }
        }
    }
    if (max3(colour.r, colour.g, colour.b) <= 0.0 && colour.a <= 0.0) discard_fragment();
    return { colour, depth };
}

// A body too small to show: a dot of fixed size.
fragment Shaded dotFragment(BodyOut in [[stage_in]], constant Uniforms &u [[buffer(0)]], constant Body &b [[buffer(1)]]) {
    float2 middle = (b.bounds.xy + b.bounds.zw) / 2.0;
    float away = length(in.position.xy - middle), radius = (b.bounds.z - b.bounds.x) / 12.0;
    float light = b.colour.w > 0.5 ? max(glow(away, radius * 1.5), 0.4 * exp(-away / radius) * saturate((radius * 6.0 - away) / radius)) : glow(away, radius);
    if (light < 0.002) discard_fragment();
    return { float4(b.colour.rgb * light, light), light > 0.5 ? 1.0 / b.shape.w : 0.0 };
}

// MARK: Galaxies

// Adds up the light of stars and the shade of dust along the line of sight. Kiloparsecs, on the galaxy's own axes.
struct Galaxy {
    float4x4 toDisc;
    float4 camera;  // w: radius
    float4 bulge;   // scale lengths; w: brightness
    float4 heights; // old stars, young stars, dust; w: opacity
    float4 turn;    // cosine and sine of the angle of the bar, exposure
};

struct ScreenOut { float4 position [[position]]; float2 texture; };

vertex ScreenOut galaxyVertex(uint id [[vertex_id]]) {
    float2 corner = quadCorner(id);
    return { float4(corner.x * 2.0 - 1.0, 1.0 - corner.y * 2.0, 0.0, 1.0), corner };
}

fragment float4 galaxyFragment(ScreenOut in [[stage_in]], constant Uniforms &u [[buffer(0)]], constant Galaxy &g [[buffer(1)]],
                               texture2d<float> map [[texture(0)]]) {
    constexpr sampler smooth(filter::linear, address::clamp_to_edge);
    float2 p = (in.texture - 0.5) * float2(1.0, -1.0) * u.viewport.xy / u.viewport.z;
    float3 way = (g.toDisc * (transpose(u.toView) * float4(normalize(float3(p, 1.0)), 0.0))).xyz, eye = g.camera.xyz;
    float radius = g.camera.w;
    const float top = 3.0;
    // Where the line runs through the cylinder around the galaxy.
    float flat_way = max(length_squared(way.xy), 1e-9), middle = -dot(eye.xy, way.xy) / flat_way;
    float inside = radius * radius - length_squared(eye.xy + way.xy * middle);
    if (inside <= 0.0) discard_fragment();
    float half_way = sqrt(inside / flat_way), slope = abs(way.z) < 1e-6 ? 1e-6 : way.z;
    float2 slab = float2(-top - eye.z, top - eye.z) / slope;
    float from = max3(0.0, middle - half_way, min(slab.x, slab.y)), to = min(middle + half_way, max(slab.x, slab.y));
    if (to <= from) discard_fragment();

    const int steps = 96;
    float3 light = 0.0, through = 1.0;
    for (int i = 0; i < steps; i++) {
        // Shorter steps near a camera inside the galaxy.
        float a = (float(i) + 0.5) / steps, share = from > 0.0 ? a : a * a, size = (to - from) / steps * (from > 0.0 ? 1.0 : 2.0 * a);
        float3 q = eye + way * (from + (to - from) * share);
        float3 disc = map.sample(smooth, q.xy / (2.0 * radius) + 0.5, level(0.0)).rgb * exp(-abs(q.z) / g.heights.xyz) / (2.0 * g.heights.xyz);
        float3 b = float3(q.x * g.turn.x + q.y * g.turn.y, -q.x * g.turn.y + q.y * g.turn.x, q.z) / g.bulge.xyz;
        float old = disc.r + g.bulge.w * exp(-1.7 * length(b));
        light += through * (float3(1.0, 0.78, 0.55) * old + float3(0.38, 0.62, 1.0) * disc.g) * size;
        through *= exp(-float3(0.45, 0.6, 0.8) * disc.b * size);
    }
    return float4((1.0 - exp(-g.turn.z * light)) * 0.85 * g.heights.w, 0.0);
}

// Puts the galaxies, which are drawn at a quarter of the size because they have no sharp edges, over the stars.
fragment float4 galaxyLightFragment(ScreenOut in [[stage_in]], texture2d<float> galaxies [[texture(0)]]) {
    constexpr sampler smooth(filter::linear, address::clamp_to_edge);
    float noise = fract(52.9829189 * fract(dot(in.position.xy, float2(0.06711056, 0.00583715)))) - 0.5;
    float3 light = galaxies.sample(smooth, in.texture).rgb;
    return float4(max(light + noise * 0.004 * sqrt(light), 0.0), 0.0);
}

// MARK: Black hole

// The dark disc and a ring of glowing gas around it. A simplified picture: light from behind is not bent.
fragment Shaded blackHoleFragment(BodyOut in [[stage_in]], constant Uniforms &u [[buffer(0)]], constant Body &b [[buffer(1)]]) {
    float2 p = float2(in.position.x - u.viewport.x / 2.0, u.viewport.y / 2.0 - in.position.y) / u.viewport.z;
    float3 way = normalize((transpose(u.toView) * float4(p, 1.0, 0.0)).xyz), centre = b.centre.xyz / b.centre.w;
    float along = dot(centre, way), miss = length(centre - way * along);
    if (along <= 0.0) discard_fragment();
    float pixel = along / u.viewport.z;
    float dark = 1.0 - smoothstep(1.0 - pixel, 1.0 + pixel, miss);
    float ring = exp(-pow((miss - 1.12) / 0.16, 2.0)) + 0.35 * exp(-(miss - 1.0) / 0.45) * (1.0 - smoothstep(2.2, 3.0, miss));
    float light = ring * (1.0 - dark);
    if (light < 0.002 && dark <= 0.0) discard_fragment();
    float cover = max(dark, saturate(light));
    return { float4(b.colour.rgb * light, cover), cover > 0.5 ? 1.0 / b.shape.w : 0.0 };
}

// MARK: Orbits

struct PathOut {
    float4 position [[position]];
    float across [[center_no_perspective]]; // pixels from the middle of the line
    float4 colour;
};

vertex PathOut pathVertex(uint id [[vertex_id]], uint piece [[instance_id]], constant float4 *points [[buffer(1)]],
                          constant float4 &colour [[buffer(2)]], constant Uniforms &u [[buffer(0)]]) {
    PathOut out = { float4(0.0, 0.0, -1.0, 1.0), 0.0, float4(0.0) };
    float3 view[2] = { (u.toView * float4(points[piece].xyz, 0.0)).xyz, (u.toView * float4(points[piece + 1].xyz, 0.0)).xyz };
    float alpha[2] = { points[piece].w, points[piece + 1].w };
    // Cut off what is behind the camera, 2 km in front of it.
    const float front = 2.0;
    if (view[0].z < front && view[1].z < front) return out;
    for (int i = 0; i < 2; i++) {
        if (view[i].z < front) {
            float share = (front - view[i].z) / (view[1 - i].z - view[i].z);
            view[i] = mix(view[i], view[1 - i], share);
            view[i].z = front;
            alpha[i] = mix(alpha[i], alpha[1 - i], share);
        }
    }
    float2 pixel[2] = { view[0].xy / view[0].z * u.viewport.z, view[1].xy / view[1].z * u.viewport.z };
    float2 along = pixel[1] - pixel[0];
    float size = length(along);
    if (size < 1e-4) return out;
    float2 corner = quadCorner(id);
    int end = int(corner.x);
    out.across = (corner.y * 2.0 - 1.0) * (u.viewport.w + 1.0);
    float2 point = pixel[end] + float2(-along.y, along.x) / size * out.across;
    // Multiplied by z, so that the GPU interpolates depth along the line correctly.
    out.position = float4(point / (u.viewport.xy / 2.0) * view[end].z, 1.0, view[end].z);
    out.colour = float4(colour.rgb, alpha[end]);
    return out;
}

fragment float4 pathFragment(PathOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float half_width = 0.5 * u.viewport.w;
    float cover = (1.0 - smoothstep(half_width - 0.5, half_width + 0.5, abs(in.across))) * in.colour.a;
    return float4(in.colour.rgb * cover, cover);
}

// MARK: Selection ring and labels

struct RingOut { float4 position [[position]]; float2 offset; float radius [[flat]]; };

vertex RingOut selectionVertex(uint id [[vertex_id]], constant float4 &ring [[buffer(1)]], constant Uniforms &u [[buffer(0)]]) {
    float2 offset = (quadCorner(id) * 2.0 - 1.0) * (ring.z + 2.0 * u.viewport.w);
    return { float4(toClip(ring.xy + offset, u), 0.0, 1.0), offset, ring.z };
}

fragment float4 selectionFragment(RingOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float light = 1.0 - smoothstep(0.4, 1.4, abs(length(in.offset) - in.radius) / u.viewport.w);
    return float4(float3(0.35, 0.60, 1.0) * light, light);
}

struct LabelOut { float4 position [[position]]; float2 texture; float4 colour [[flat]]; };

vertex LabelOut labelVertex(uint id [[vertex_id]], constant float4 *label [[buffer(1)]], constant Uniforms &u [[buffer(0)]]) {
    float2 corner = quadCorner(id); // label[0]: x, y, width, height in pixels
    return { float4(toClip(label[0].xy + corner * label[0].zw, u), 0.0, 1.0), corner, label[1] };
}

fragment float4 labelFragment(LabelOut in [[stage_in]], texture2d<float> text [[texture(0)]]) {
    constexpr sampler smooth(filter::linear);
    return in.colour * text.sample(smooth, in.texture).r;
}
