// Follows Bodies.metal, which holds the parts shared with the sky map.

// MARK: Stars

struct StarOut {
    float4 position [[position]];
    float2 offset;
    float3 colour [[flat]];
    float3 shape [[flat]]; // blur in pixels, reach in blurs, exposure
};

vertex StarOut backgroundStarVertex(uint corner [[vertex_id]], uint id [[instance_id]], constant float3 *directions [[buffer(1)]],
                                    constant float4 *appearance [[buffer(2)]], constant float *distances [[buffer(3)]],
                                    constant Uniforms &u [[buffer(0)]]) {
    StarOut out = { float4(0.0, 0.0, -1.0, 1.0), float2(0.0), appearance[id].rgb, float3(0.0) };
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
    float exposure = exposureOf(magnitude, u.sky.x) * strength;
    float3 view = (u.toView * float4(direction, 0.0)).xyz;
    if (exposure < 0.004 || view.z < 0.05) return out;
    // Among the stars of a cluster some come very close; their light must not fill the picture.
    exposure = min(exposure, 4000.0);
    float blur = blurOf(u), reach = reachOf(exposure);
    out.offset = (quadCorner(corner) * 2.0 - 1.0) * (reach * blur + 1.0);
    out.position = float4((view.xy / view.z * u.viewport.z + out.offset) / (u.viewport.xy / 2.0), 0.0, 1.0);
    out.shape = float3(blur, reach, exposure);
    return out;
}

fragment float4 backgroundStarFragment(StarOut in [[stage_in]]) {
    return float4(pointLight(length(in.offset) / in.shape.x, in.shape.y, in.shape.z, in.colour), 0.0); // added to what is behind
}

// MARK: Milky Way

// The light of all stars that are too faint to be drawn one by one, from a map of the whole sky on ICRS axes. The middle
// of the map is at right ascension 0, which increases to the left.
struct ScreenOut { float4 position [[position]]; float2 texture; };

vertex ScreenOut screenVertex(uint id [[vertex_id]]) {
    float2 corner = quadCorner(id);
    return { float4(corner.x * 2.0 - 1.0, 1.0 - corner.y * 2.0, 0.0, 1.0), corner };
}

// Hides the steps between neighbouring dark tones.
static float grain(float2 pixel) { return fract(52.9829189 * fract(dot(pixel, float2(0.06711056, 0.00583715)))) - 0.5; }

fragment float4 milkyWayFragment(ScreenOut in [[stage_in]], constant Uniforms &u [[buffer(0)]], texture2d<float> map [[texture(0)]]) {
    constexpr sampler smooth(filter::linear, mip_filter::linear, s_address::repeat, t_address::clamp_to_edge, max_anisotropy(8));
    float2 p = (in.texture - 0.5) * float2(1.0, -1.0) * u.viewport.xy / u.viewport.z;
    float3 way = normalize((transpose(u.toView) * float4(p, 1.0, 0.0)).xyz);
    float across = length(way.xy), pixel = 1.0 / u.viewport.z / (1.0 + dot(p, p));
    float2 uv = float2(0.5 - atan2(way.y, way.x) / (2.0 * M_PI_F), 0.5 - atan2(way.z, across) / M_PI_F);
    float wide = pixel / (2.0 * M_PI_F * max(across, 0.001)), high = pixel / M_PI_F;
    float3 light = 1.0 - exp(-u.sky.y * map.sample(smooth, uv, gradient2d(float2(min(wide, 0.5), 0.0), float2(0.0, high))).rgb);
    return float4(max(light + grain(in.position.xy) * 0.004 * sqrt(light), 0.0), 0.0);
}

// MARK: Bodies

fragment Shaded bodyFragment(BodyOut in [[stage_in]], constant Uniforms &u [[buffer(0)]], constant Body &b [[buffer(1)]],
                             constant float4 *rings [[buffer(2)]], texture2d<float> map [[texture(0)]], texture2d<float> scan [[texture(1)]]) {
    Shaded result = shadeBody(in.position.xy, u, b, rings, map, scan);
    if (max3(result.colour.r, result.colour.g, result.colour.b) <= 0.0 && result.colour.a <= 0.0) discard_fragment();
    return result;
}

// A body too small to show, as a point of light like the stars. b.shape.y is its exposure.
fragment Shaded dotFragment(BodyOut in [[stage_in]], constant Uniforms &u [[buffer(0)]], constant Body &b [[buffer(1)]]) {
    float2 middle = (b.bounds.xy + b.bounds.zw) / 2.0;
    float blur = blurOf(u), limit = (b.bounds.z - b.bounds.x) / 2.0 / blur, away = length(in.position.xy - middle) / blur;
    float3 light = pointLight(away, min(limit, reachOf(b.shape.y)), b.shape.y, b.colour.rgb);
    float most = max3(light.r, light.g, light.b);
    if (most < 0.0005) discard_fragment();
    return { float4(light, most), most > 0.5 ? 1.0 / b.shape.w : 0.0 };
}

// MARK: The Sun's glare

// Light spread by the camera itself, as in every photograph with the Sun in it. A visual effect, not something in space.
struct Glare { float4 place; float4 colour; }; // centre and radius of the disc in pixels, width of the glare; w: strength

struct GlareOut { float4 position [[position]]; float2 offset; };

vertex GlareOut glareVertex(uint id [[vertex_id]], constant Glare &g [[buffer(1)]], constant Uniforms &u [[buffer(0)]]) {
    float2 offset = (quadCorner(id) * 2.0 - 1.0) * (g.place.z + g.place.w * 22.0);
    return { float4(toClip(g.place.xy + offset, u), 0.0, 1.0), offset };
}

fragment float4 glareFragment(GlareOut in [[stage_in]], constant Glare &g [[buffer(1)]]) {
    float away = max(length(in.offset) - g.place.z, 0.0) / g.place.w;
    float edge = 1.0 - away / 22.0;
    float light = (1.1 / pow(1.0 + away * away * 0.6, 1.5) + 0.05 / (1.0 + away * away * 0.12)) * saturate(edge * edge * 1.6);
    // Not on a disc large enough to be seen, which would lose its darker edge.
    light *= g.place.z > 0.0 ? 0.6 * smoothstep(g.place.z - 2.0, g.place.z + 1.0, length(in.offset)) : 1.0;
    light *= g.colour.w;
    return float4(1.0 - exp(-light * g.colour.rgb), 0.0);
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
    float3 light = galaxies.sample(smooth, in.texture).rgb;
    return float4(max(light + grain(in.position.xy) * 0.004 * sqrt(light), 0.0), 0.0);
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

// MARK: Satellites

struct Swarm {
    float4x4 toSky;  // from the satellites' axes to ICRS
    float4 centre;   // Earth's centre from the camera, km; w: seconds since the positions were calculated
    float4 sun;      // direction to the Sun on the satellites' axes; w: Earth's radius
};

struct SatelliteOut { float4 position [[position]]; float2 offset; float4 colour [[flat]]; float radius [[flat]]; };

// Two values for each satellite: place in km and kind (negative hides it), then velocity in km/s.
vertex SatelliteOut satelliteVertex(uint corner [[vertex_id]], uint id [[instance_id]], constant float4 *states [[buffer(1)]],
                                    constant Swarm &s [[buffer(2)]], constant Uniforms &u [[buffer(0)]]) {
    SatelliteOut out = { float4(0.0, 0.0, -1.0, 1.0), float2(0.0), float4(0.0), 0.0 };
    float4 start = states[id * 2];
    if (start.w < 0.0) return out;
    // Between two calculations a satellite falls freely, for a few seconds.
    float seconds = s.centre.w, away = length(start.xyz);
    float3 place = start.xyz + seconds * (states[id * 2 + 1].xyz - 0.5 * seconds * 398600.4 / (away * away * away) * start.xyz);
    float3 view = (u.toView * float4((s.toSky * float4(place, 0.0)).xyz + s.centre.xyz, 0.0)).xyz;
    if (view.z < 2.0) return out;
    float along = dot(place, s.sun.xyz);
    bool lit = along > 0.0 || length(place - along * s.sun.xyz) > s.sun.w;
    out.radius = (start.w > 0.5 ? 3.2 : 1.5) * u.viewport.w;
    out.colour = float4(lit ? (start.w > 0.5 ? float3(1.0, 0.55, 0.12) : float3(1.0, 0.70, 0.26)) : float3(0.16, 0.28, 0.52), lit ? 0.95 : 0.8);
    out.offset = (quadCorner(corner) * 2.0 - 1.0) * (out.radius + 1.0);
    out.position = float4((view.xy / view.z * u.viewport.z + out.offset) / (u.viewport.xy / 2.0), 1.0 / view.z, 1.0);
    return out;
}

fragment float4 satelliteFragment(SatelliteOut in [[stage_in]]) {
    float cover = (1.0 - smoothstep(in.radius - 0.7, in.radius + 0.7, length(in.offset))) * in.colour.a;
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
