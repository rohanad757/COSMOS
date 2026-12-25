
// Neutron stars and pulsars for Cosmic Science. Appended to Science.metal, whose helpers it uses. Layouts mirror SpinningStars.swift.
// x is right, y up and z towards the observer.

// MARK: Neutron star

struct NeutronUniforms {
    float4 viewport; // width, height, pixels per km, samples
    float4 star;     // radius as seen from afar (km), true radius (km), pixels per point, entries of the table less one
    float4 axis, meridian;
    float4 pole;     // direction, radius of a hot spot (radians)
    float4 options;  // 1 = tint what would be hidden, 1 = hot spots, 1 = outline of the true size
};

static float3 surfaceLight(float2 place, constant NeutronUniforms &u, constant float *angles) {
    float across = length(place), sine = across / u.star.x;
    if (sine >= 1.0) return float3(0.0012, 0.0018, 0.004);
    // How far around the star the light of this place comes from. NeutronStar.angleAround filled the table.
    float at = asin(sine) / (M_PI_F / 2.0) * u.star.w;
    uint entry = min(uint(at), uint(u.star.w) - 1);
    float around = mix(angles[entry], angles[entry + 1], at - float(entry));
    float2 way = across > 1e-6 ? place / across : float2(1.0, 0.0);
    float3 spot = float3(sin(around) * way, cos(around));

    float3 colour = float3(0.30, 0.42, 0.72);
    if (u.options.x > 0.5) colour = mix(colour, float3(0.80, 0.38, 0.14), smoothstep(-0.01, 0.01, around - M_PI_F / 2.0));
    float height = dot(spot, u.axis.xyz);
    float latitude = asin(clamp(height, -1.0, 1.0)), longitude = atan2(dot(spot, cross(u.axis.xyz, u.meridian.xyz)), dot(spot, u.meridian.xyz));
    float step = M_PI_F / 12.0;
    float toParallel = abs(latitude - round(latitude / step) * step), toMeridian = abs(longitude - round(longitude / step) * step) * cos(latitude);
    colour *= 1.0 - 0.55 * (1.0 - smoothstep(0.006, 0.018, min(toParallel, toMeridian)));
    // Only so that it looks like a ball.
    colour *= 0.35 + 0.65 * sqrt(1.0 - sine * sine);
    if (u.options.y > 0.5) {
        float off = acos(clamp(abs(dot(spot, u.pole.xyz)), 0.0, 1.0));
        colour = mix(float3(0.92, 0.95, 1.0), colour, smoothstep(u.pole.w - 0.012, u.pole.w + 0.012, off));
    }
    return colour;
}

fragment float4 neutronFragment(float4 position [[position]], constant NeutronUniforms &u [[buffer(0)]], constant float *angles [[buffer(1)]]) {
    uint samples = uint(u.viewport.w);
    float3 light = float3(0.0);
    for (uint i = 0; i < samples; i++) {
        float2 pixel = position.xy + sampleOffset(i, samples) - u.viewport.xy / 2.0;
        light += surfaceLight(float2(pixel.x, -pixel.y) / u.viewport.z, u, angles);
    }
    light /= float(samples);
    if (u.options.z > 0.5) {
        float2 middle = position.xy - u.viewport.xy / 2.0;
        float off = abs(length(middle) - u.star.y * u.viewport.z) / u.star.z;
        float dashes = smoothstep(-0.2, 0.2, sin(atan2(middle.y, middle.x) * 40.0));
        light = mix(light, float3(0.35, 1.0, 0.55), 0.85 * dashes * (1.0 - smoothstep(0.5, 1.2, off)));
    }
    return float4(light, 1.0);
}

// MARK: Pulsar

struct PulsarUniforms {
    float4 viewport; // width, height, focal length (pixels), pixels per point
    float4 axis, meridian;
    float4 pole;     // direction, radius of a beam (radians)
    float4 side;     // at a right angle to the pole; brightness of the beam that reaches the observer
    float4 options;  // distance of the observer (star radii), 1 = beams, 1 = field lines, 1 = spin axis
};

// A tenth at the stated radius, as in PulsarBeam. `sharpness` is ln 10 / (1 - cos radius).
static float beamProfile(float cosine, float sharpness) { return exp(sharpness * (abs(cosine) - 1.0)); }

fragment float4 pulsarFragment(float4 position [[position]], constant PulsarUniforms &u [[buffer(0)]]) {
    float2 pixel = position.xy - u.viewport.xy / 2.0;
    float3 way = normalize(float3(pixel.x, -pixel.y, -u.viewport.z));
    float distance = u.options.x;
    // The closest point of the line of sight to the star's centre.
    float along = -way.z * distance, closest = distance * length(way.xy);
    float3 light = float3(0.0012, 0.0018, 0.004);
    bool hits = closest < 1.0;
    if (hits) {
        float3 spot = float3(0.0, 0.0, distance) + way * (along - sqrt(1.0 - closest * closest));
        float latitude = asin(clamp(dot(spot, u.axis.xyz), -1.0, 1.0));
        float longitude = atan2(dot(spot, cross(u.axis.xyz, u.meridian.xyz)), dot(spot, u.meridian.xyz)), step = M_PI_F / 6.0;
        float line = min(abs(latitude - round(latitude / step) * step), abs(longitude - round(longitude / step) * step) * cos(latitude));
        float3 colour = float3(0.42, 0.56, 0.90) * (1.0 - 0.4 * (1.0 - smoothstep(0.01, 0.04, line))) * (0.35 + 0.65 * sqrt(1.0 - closest * closest));
        float edge = u.viewport.z / distance; // pixels per star radius
        light = mix(light, colour, smoothstep(0.0, 1.5, (1.0 - closest) * edge));
    }
    if (u.options.y > 0.5) {
        // The waves thin out with the square of the distance. Measured by the angle around the star, equal steps then weigh the same.
        float apart = max(closest, 1e-3);
        float3 nearest = (float3(0.0, 0.0, distance) + way * along) / apart;
        float from = -atan2(along, apart), to = hits ? -acos(min(1.0, apart)) : M_PI_F / 2.0;
        const uint count = 64;
        float sum = 0.0, sharpness = 2.302585 / (1.0 - cos(u.pole.w));
        for (uint i = 0; i < count; i++) {
            float angle = from + (to - from) * (float(i) + 0.5) / float(count);
            sum += beamProfile(dot(cos(angle) * nearest + sin(angle) * way, u.pole.xyz), sharpness);
        }
        light += float3(0.36, 0.60, 1.0) * 1.5 * sum * max(0.0, to - from) / float(count) / apart;
        // The glare when a beam points here.
        light += float3(0.62, 0.78, 1.0) * u.side.w * 1.1 * exp(-closest / 1.3);
    }
    return float4(1.0 - exp(-1.5 * light), 1.0);
}

struct FieldPoint {
    float4 position [[position]];
    float3 place;
    float across;
    float3 colour;
};

// 24 lines of a magnet's field and the spin axis, each a chain of 48 short strips of two triangles.
vertex FieldPoint fieldVertex(uint id [[vertex_id]], constant PulsarUniforms &u [[buffer(0)]]) {
    const uint pieces = 48;
    uint line = id / (pieces * 6), piece = id / 6 % pieces, corner = id % 6;
    bool isEnd = corner == 1 || corner == 2 || corner == 4, isLeft = corner == 0 || corner == 1 || corner == 3;
    float3 other = cross(u.pole.xyz, u.side.xyz), ends[2];
    for (uint i = 0; i < 2; i++) {
        float part = float(piece + i) / float(pieces);
        if (line < 24) {
            // r = L sin²θ, from surface to surface.
            const float reaches[3] = { 1.8, 3.0, 5.2 };
            float reach = reaches[line / 8], start = asin(sqrt(1.0 / reach)), angle = mix(start, M_PI_F - start, part), around = float(line % 8) * M_PI_F / 4.0;
            float r = reach * sin(angle) * sin(angle);
            ends[i] = r * (cos(angle) * u.pole.xyz + sin(angle) * (cos(around) * u.side.xyz + sin(around) * other));
        } else {
            ends[i] = u.axis.xyz * mix(1.0, 2.4, part) * (line == 24 ? 1.0 : -1.0);
        }
    }
    float2 screen[2];
    for (uint i = 0; i < 2; i++) screen[i] = ends[i].xy * u.viewport.z / (u.options.x - ends[i].z);
    float2 way = screen[1] - screen[0];
    float2 normal = length(way) > 1e-4 ? normalize(float2(-way.y, way.x)) : float2(0.0, 1.0);
    float width = 1.1 * u.viewport.w;
    FieldPoint out;
    out.across = isLeft ? 1.0 : -1.0;
    out.place = ends[isEnd ? 1 : 0];
    float2 at = screen[isEnd ? 1 : 0] + normal * out.across * width;
    out.position = float4(at / (u.viewport.xy / 2.0), 0.0, 1.0);
    out.colour = line < 24 ? float3(0.05, 0.16, 0.23) : float3(0.60, 0.48, 0.18);
    bool isShown = line < 24 ? u.options.z > 0.5 : u.options.w > 0.5;
    if (!isShown) out.position = float4(2.0, 2.0, 0.0, 1.0);
    return out;
}

fragment float4 fieldFragment(FieldPoint in [[stage_in]], constant PulsarUniforms &u [[buffer(0)]]) {
    // Hidden behind the star?
    float3 eye = float3(0.0, 0.0, u.options.x), way = in.place - eye;
    float a = dot(way, way), b = dot(eye, way), root = b * b - a * (dot(eye, eye) - 1.0);
    if (root > 0.0 && (-b - sqrt(root)) / a < 0.995) discard_fragment();
    return float4(in.colour * (1.0 - smoothstep(0.3, 1.0, abs(in.across))), 0.0);
}
