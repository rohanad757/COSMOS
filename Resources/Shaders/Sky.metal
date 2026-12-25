// Follows Bodies.metal, which holds planets and points of light.
//
// Layouts mirror SkyRenderer.swift. Only 16-byte fields are used, so Swift and Metal agree on the offsets.
//
// "Frame" is the sky being shown: x north, y west, z up with a location, or the equator of date without one.
// "View" is x right, y up, z towards the middle of the picture. The projection is stereographic.
//
// Two passes. The first adds up light in a picture of floating-point numbers, multiplied by the exposure, so that 1 begins to be
// overexposed: Milky Way, stars, planets, then the light of the air in front of them, then the ground, whose cover is kept in alpha.
// The second turns that into colours for the screen and draws lines and names over it, but no lines over the ground.

struct SkyUniforms {
    float4x4 fromICRS;      // ICRS to frame
    float4x4 toView;        // frame to view
    float4x4 toEquatorial;  // frame to equator of date
    float4 viewport;        // width, height, 2 x focal length, pixels per point; all in pixels
    float4 sky;             // faintest magnitude without air, 1 = refract, 1 = hide what is below the horizon, magnitudes gained by zooming
    float4 grid;            // frame grid step, equatorial grid step (degrees, 0 = off), 1 = horizon line, strength of the Milky Way
    float4 sun;             // direction in the frame; w: its share of the full sunlight
    float4 moon;            // direction in the frame; w: its light compared with the Sun's
    float4 air;             // 1 if there is air, exposure per cd/m2, natural and artificial light of the night sky in cd/m2
    float4 slices;          // where Sun and Moon stand in the table of skies, 0 to 1, or -1 when they are too low to matter
    float4 look;            // seconds for twinkling, its strength, 1 = red picture for dark-adapted eyes
    float4 observer;        // velocity in units of the speed of light on ICRS axes
    float4 ground;          // light on the ground for each colour, times exposure, as it leaves a white surface
    float4 landscape;       // highest and lowest degrees of the photo, the azimuth of its left edge in turns, its factor to true reflection
};

struct Sprite { float4 centre; float4 colour; float4 light; }; // centre: x, y, radius (pixels), kind

// SkyAtmosphere.size
constant float3 skyTableSize = float3(48.0, 48.0, 64.0); // azimuth, altitude, sun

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

static float brightness(float3 colour) { return dot(colour, float3(0.2126, 0.7152, 0.0722)); }

// Red light spoils the eyes' adaptation to the dark the least.
static float4 forNight(float4 colour, constant SkyUniforms &u) {
    return u.look.z > 0.5 ? float4(brightness(colour.rgb) * 1.3, 0.0, 0.0, colour.a) : colour;
}

static float aboveGround(float4 position, texture2d<float> light) { return 1.0 - saturate(light.read(uint2(position.xy)).a); }

static float2 skyCorner(uint id) { return float2(id & 1, id >> 1) * 2.0 - 1.0; }

static float4 toScreen(float2 pixel, constant SkyUniforms &u) {
    return float4(pixel.x / u.viewport.x * 2.0 - 1.0, 1.0 - pixel.y / u.viewport.y * 2.0, 0.0, 1.0);
}

vertex float4 fullScreenVertex(uint id [[vertex_id]]) {
    const float2 corner = float2((id << 1) & 2, id & 2);
    return float4(corner * 2.0 - 1.0, 0.0, 1.0);
}

static float3 frameDirection(float2 pixel, constant SkyUniforms &u) {
    float2 p = float2(pixel.x - u.viewport.x / 2.0, u.viewport.y / 2.0 - pixel.y) / u.viewport.z;
    float r = dot(p, p);
    float3 view = float3(2.0 * p, 1.0 - r) / (1.0 + r);
    return (transpose(u.toView) * float4(view, 0.0)).xyz;
}

// The angle one pixel covers, in radians. Stereographic projection keeps it equal in all directions.
static float pixelAngle(float2 pixel, constant SkyUniforms &u) {
    float2 p = (pixel - u.viewport.xy / 2.0) / u.viewport.z;
    return 2.0 / u.viewport.z / (1.0 + dot(p, p));
}

// MARK: Light of the air

// Places in the tables of SkyAtmosphere.swift.
static float altitudeRow(float altitude) { return (sqrt(clamp(altitude * 2.0 / M_PI_F, 0.0, 1.0)) * (skyTableSize.y - 1.0) + 0.5) / skyTableSize.y; }

static float3 scattered(float3 direction, float altitude, float3 source, float slice, texture3d<float> skies) {
    constexpr sampler smooth(filter::linear, address::clamp_to_edge);
    float azimuth = abs(atan2(source.x * direction.y - source.y * direction.x, dot(source.xy, direction.xy)));
    float column = (sqrt(azimuth / M_PI_F) * (skyTableSize.x - 1.0) + 0.5) / skyTableSize.x;
    return exp(skies.sample(smooth, float3(column, altitudeRow(altitude), slice), level(0.0)).rgb);
}

// cd/m2 for each colour, as SkyConditions.luminance(toward:).
static float3 skyLight(float3 direction, constant SkyUniforms &u, texture3d<float> skies) {
    float altitude = altitudeOf(direction), up = max(direction.z, 0.0);
    float3 light = float3(0.876, 1.015, 1.165) * u.air.z * (1.0 + 0.8 * pow(1.0 - up, 4.0));
    light += float3(1.427, 0.935, 0.541) * u.air.w * (1.0 + 5.0 * exp(-up * 5.0));
    if (u.slices.x >= 0.0) light += scattered(direction, altitude, u.sun.xyz, u.slices.x, skies) * u.sun.w;
    if (u.slices.y >= 0.0) light += scattered(direction, altitude, u.moon.xyz, u.slices.y, skies) * u.moon.w;
    return light;
}

static float3 airPassed(float altitude, texture2d<float> passed) {
    constexpr sampler smooth(filter::linear, address::clamp_to_edge);
    return passed.sample(smooth, float2(altitudeRow(altitude), 0.5), level(0.0)).rgb;
}

// SkyConditions.faintestMagnitude(onLuminance:)
static float faintestOn(float luminance) {
    float b = luminance / 3.183e-6;
    float2 ck = b < 1500.0 ? float2(-9.80, -1.90) : float2(-8.35, -5.90);
    return -16.57 - 2.5 * (ck.x + 2.0 * log10(1.0 + sqrt(pow(10.0, ck.y) * b)));
}

// In faint light the eye sees with its rods, which know no colours and are most sensitive to blue-green, so nights look bluish.
// By day colours are a little stronger, as in most photographs. SkyConditions.asSeen does the same for the night.
static float3 asSeen(float3 light) {
    float b = brightness(light), rods = 1.0 - smoothstep(-2.6, 0.3, log10(max(b, 1e-6)));
    float3 day = max(mix(float3(b), light, 1.3), 0.0);
    return mix(day, b * float3(0.62, 0.98, 2.31), rods * 0.72);
}

static float ditherOf(float2 pixel) { return fract(52.9829189 * fract(dot(pixel, float2(0.06711056, 0.00583715)))) - 0.5; }

// Around a low Sun the sky is up to a hundred times brighter than the rest. An eye copes with that; a screen would show a large white patch.
// Light above the knee grows only with its logarithm. The colour stays.
static float3 eased(float3 light) {
    constexpr float knee = 0.45;
    float b = brightness(light);
    return b <= knee ? light : light * ((knee + 0.32 * log(1.0 + (b - knee) / 0.32)) / b);
}

fragment float4 airFragment(float4 position [[position]], constant SkyUniforms &u [[buffer(0)]], texture3d<float> skies [[texture(0)]]) {
    float3 light = skyLight(frameDirection(position.xy, u), u, skies);
    return float4(eased(asSeen(light) * u.air.y) * u.slices.z, 0.0);
}

// MARK: Milky Way

// The light of all stars that are too faint to be drawn one by one, from a map of the whole sky on ICRS axes. The middle
// of the map is at right ascension 0, which increases to the left.
fragment float4 skyMilkyWayFragment(float4 position [[position]], constant SkyUniforms &u [[buffer(0)]], texture2d<float> map [[texture(0)]],
                                    texture2d<float> passed [[texture(1)]]) {
    constexpr sampler smooth(filter::linear, mip_filter::linear, s_address::repeat, t_address::clamp_to_edge, max_anisotropy(8));
    float3 seen = frameDirection(position.xy, u), direction = seen;
    float3 kept = float3(1.0);
    if (u.sky.y > 0.0) {
        float altitude = altitudeOf(seen);
        direction = raise(seen, -refraction(altitude - refraction(altitude)));
        if (u.air.x > 0.0) kept = airPassed(altitude, passed);
    }
    float3 way = (transpose(u.fromICRS) * float4(direction, 0.0)).xyz;
    float across = length(way.xy), pixel = pixelAngle(position.xy, u);
    float2 uv = float2(0.5 - atan2(way.y, way.x) / (2.0 * M_PI_F), 0.5 - atan2(way.z, across) / M_PI_F);
    float wide = pixel / (2.0 * M_PI_F * max(across, 0.001)), high = pixel / M_PI_F;
    float3 light = map.sample(smooth, uv, gradient2d(float2(min(wide, 0.5), 0.0), float2(0.0, high))).rgb;
    return float4(light * kept * u.grid.w, 0.0);
}

// MARK: Stars

struct SkyStarOut {
    float4 position [[position]];
    float2 offset;           // pixels from the centre
    float3 colour [[flat]];
    float3 shape [[flat]];   // blur in pixels, reach in blurs, exposure
};

static float skyBlur(constant SkyUniforms &u) { return max(0.62 * u.viewport.w, 0.8); }
static float skyReach(float exposure) { return max((1.0 + 0.22 * log2(1.0 + exposure)) * sqrt(2.0 * log(max(exposure / 0.002, 1.5))), 3.4 * pow(exposure, 1.0 / 3.0)) + 1.0; }
// Bright stars also get a larger core, which a screen with its short range of brightness needs to tell them apart.
static float skyCore(float exposure) { return 1.0 + 0.22 * log2(1.0 + exposure); }

// As a camera records a point: a small blur and a faint, wide halo. Brighter stars look larger because more of the halo shows.
static float3 skyPoint(float distance, float reach, float exposure, float3 colour) {
    float core = skyCore(exposure), halo = 0.010 / pow(1.0 + distance * distance / 5.0, 1.5);
    return exposure * (exp(-0.5 * distance * distance / (core * core)) + halo) * (1.0 - smoothstep(reach * 0.7, reach, distance)) * colour;
}

// Slow and quick waves that never repeat together, from -1 to 1. Different for every star.
static float flicker(float time, float id) {
    float phase = fract(id * 0.6180339887) * 6.2831853, pace = 0.8 + 0.5 * fract(id * 0.7548776662);
    return (sin(time * 9.1 * pace + phase) + sin(time * 14.7 * pace + phase * 3.0) + sin(time * 23.3 * pace + phase * 7.0)) / 3.0;
}

static SkyStarOut placeStar(float3 direction, float magnitude, float3 colour, uint corner, uint id, constant SkyUniforms &u,
                            texture3d<float> skies, texture2d<float> passed) {
    SkyStarOut out = { float4(0.0, 0.0, -1.0, 1.0), float2(0.0), colour, float3(0.0) }; // outside the picture unless set below
    direction = (u.fromICRS * float4(direction, 0.0)).xyz;
    if (u.sky.y > 0.0) direction = raise(direction, refraction(altitudeOf(direction)));
    if (u.sky.z > 0.0 && direction.z < -0.01) return out;
    float3 view = (u.toView * float4(direction, 0.0)).xyz;
    if (view.z < -0.8) return out;
    float2 centre = view.xy / (1.0 + view.z) * u.viewport.z;
    if (any(abs(centre) > u.viewport.xy * 0.5 + 60.0 * u.viewport.w)) return out;

    float limit = u.sky.x;
    if (u.air.x > 0.0) {
        float altitude = altitudeOf(direction);
        float3 kept = airPassed(altitude, passed);
        float share = brightness(kept);
        limit = faintestOn(brightness(skyLight(direction, u, skies)));
        magnitude -= 2.5 * log10(max(share, 1e-6));
        out.colour *= kept / max(share, 1e-6); // redder near the horizon
        // The unsteady air moves light away and back, more where there is more air. Colours flicker apart near the horizon.
        float air = 1.0 / (max(direction.z, 0.0) + 0.06), strength = u.look.y * min(0.05 * pow(air, 1.3), 0.75);
        out.colour *= exp(strength * float3(flicker(u.look.x, float(id)), flicker(u.look.x + 0.012 * air, float(id)), flicker(u.look.x + 0.024 * air, float(id))));
    }
    limit += u.sky.w;
    float above = limit - magnitude;
    if (above <= 0.0) return out;
    float exposure = min(0.10 * pow(10.0, 0.4 * above) * smoothstep(0.0, 0.6, above), 900.0);
    float blur = skyBlur(u), reach = skyReach(exposure);
    out.offset = skyCorner(corner) * (reach * blur + 1.0);
    out.position = float4((centre + out.offset) / (u.viewport.xy / 2.0), 0.0, 1.0);
    out.shape = float3(blur, reach, exposure);
    return out;
}

// Small squares rather than point primitives, whose centres the GPU rounds to half pixels.
vertex SkyStarOut skyStarVertex(uint corner [[vertex_id]], uint id [[instance_id]], constant float3 *directions [[buffer(1)]],
                                constant float4 *appearance [[buffer(2)]], constant SkyUniforms &u [[buffer(0)]],
                                texture3d<float> skies [[texture(0)]], texture2d<float> passed [[texture(1)]]) {
    return placeStar(directions[id], appearance[id].a, appearance[id].rgb, corner, id, u, skies, passed);
}

// Stars of the large catalogue: direction and magnitude, then colour. They are so far away that only the observer's motion shifts them.
vertex SkyStarOut faintStarVertex(uint corner [[vertex_id]], uint id [[instance_id]], constant float4 *stars [[buffer(1)]], constant SkyUniforms &u [[buffer(0)]],
                                  texture3d<float> skies [[texture(0)]], texture2d<float> passed [[texture(1)]]) {
    float4 star = stars[id * 2];
    return placeStar(normalize(star.xyz + u.observer.xyz), star.w, stars[id * 2 + 1].rgb, corner, id, u, skies, passed);
}

fragment float4 skyStarFragment(SkyStarOut in [[stage_in]]) {
    return float4(skyPoint(length(in.offset) / in.shape.x, in.shape.y, in.shape.z, in.colour), 0.0); // added to what is behind
}

// MARK: Sun, Moon and planets

struct SpriteOut {
    float4 position [[position]];
    float2 offset;
    float4 colour [[flat]];
    float2 shape [[flat]]; // radius in pixels, kind
    float2 extra [[flat]]; // exposure, reach in blurs
};

// Kinds: 0 a point of light, 1 glare around something bright, 2 a ring.
vertex SpriteOut spriteVertex(uint id [[vertex_id]], constant Sprite &s [[buffer(1)]], constant SkyUniforms &u [[buffer(0)]]) {
    float point = skyReach(s.light.x), reach = s.centre.w < 0.5 ? point * skyBlur(u) + 1.0 : s.centre.w < 1.5 ? s.centre.z : s.centre.z + 2.0 * u.viewport.w;
    float2 offset = skyCorner(id) * reach;
    return { toScreen(s.centre.xy + float2(offset.x, -offset.y), u), offset, s.colour, float2(s.centre.z, s.centre.w), float2(s.light.x, point) };
}

fragment float4 pointFragment(SpriteOut in [[stage_in]], constant SkyUniforms &u [[buffer(0)]]) {
    if (in.shape.y < 0.5) return float4(skyPoint(length(in.offset) / skyBlur(u), in.extra.y, in.extra.x, in.colour.rgb), 0.0);
    // Light scattered in the eye or camera: strongest at the edge of the disc, whose radius is colour.a.
    float distance = length(in.offset), out = max(distance - in.colour.a, 0.0) / (in.shape.x - in.colour.a);
    float light = in.extra.x * pow(1.0 - saturate(out), 2.0) / (1.0 + 90.0 * out * out);
    return float4(in.colour.rgb * light, 0.0);
}

fragment float4 ringFragment(SpriteOut in [[stage_in]], constant SkyUniforms &u [[buffer(0)]]) {
    float2 p = in.offset;
    float away = abs(length(p) - in.shape.x) / u.viewport.w;
    // Four arcs with gaps, like the reticle of a telescope.
    float gap = smoothstep(0.10, 0.16, min(abs(p.x), abs(p.y)) / in.shape.x);
    float ring = (1.0 - smoothstep(0.5, 1.4, away)) * gap * in.colour.a;
    return forNight(float4(in.colour.rgb * ring, ring), u);
}

struct Globe {
    float4 bounds;  // left, top, right, bottom in pixels
    float4 tint;    // colour and strength of its light after the air
    float4 squash;  // the vertical on screen, y up, and by how much refraction flattens the disc along it
};
struct GlobeOut { float4 position [[position]]; };

vertex GlobeOut globeVertex(uint id [[vertex_id]], constant Globe &g [[buffer(3)]], constant SkyUniforms &u [[buffer(0)]]) {
    float2 corner = float2(id & 1, id >> 1);
    return { toScreen(mix(g.bounds.xy, g.bounds.zw, corner), u) };
}

// `camera` is a second, flat camera that looks straight at the body. Over the width of a planet the two projections agree.
fragment float4 globeFragment(GlobeOut in [[stage_in]], constant Uniforms &camera [[buffer(0)]], constant Body &b [[buffer(1)]], constant float4 *rings [[buffer(2)]],
                              constant Globe &g [[buffer(3)]], texture2d<float> map [[texture(0)]], texture2d<float> scan [[texture(1)]]) {
    float2 middle = camera.viewport.xy / 2.0, p = (in.position.xy - middle) * float2(1.0, -1.0);
    p += g.squash.xy * dot(p, g.squash.xy) * g.squash.z;
    float4 colour = shadeBody(middle + p * float2(1.0, -1.0), camera, b, rings, map, scan).colour;
    return float4(colour.rgb * g.tint.rgb, colour.a);
}

// MARK: Ground

fragment float4 groundFragment(float4 position [[position]], constant SkyUniforms &u [[buffer(0)]], texture2d<float> photo [[texture(0)]]) {
    constexpr sampler smooth(filter::linear, mip_filter::linear, s_address::repeat, t_address::clamp_to_edge, max_anisotropy(8));
    float3 direction = frameDirection(position.xy, u);
    float altitude = altitudeOf(direction), pixel = pixelAngle(position.xy, u);
    float below = 1.0 - smoothstep(-0.7, 0.7, altitude / pixel);
    if (u.landscape.w <= 0.0) return float4(float3(0.11, 0.12, 0.085) * u.ground.rgb * below, below);
    float degrees = altitude * 180.0 / M_PI_F;
    if (degrees > u.landscape.x) discard_fragment();
    float span = (u.landscape.x - u.landscape.y) * M_PI_F / 180.0, across = max(length(direction.xy), 0.02);
    float2 uv = float2(-atan2(direction.y, direction.x) / (2.0 * M_PI_F) - u.landscape.z, (u.landscape.x - degrees) / (u.landscape.x - u.landscape.y));
    float4 colour = photo.sample(smooth, uv, gradient2d(float2(min(pixel / (2.0 * M_PI_F * across), 0.25), 0.0), float2(0.0, pixel / span)));
    // The photo ends below; from there on only its blurred last rows are known.
    colour = mix(colour, photo.sample(smooth, float2(uv.x, 0.93), level(7.0)), smoothstep(0.90, 1.0, uv.y));
    float cover = max(colour.a, below);
    return float4(colour.rgb * u.landscape.w * u.ground.rgb * cover, cover);
}

// MARK: Sky survey and constellation artwork

constant uint gridSquares = 16; // SkyScene.gridSquares

static float2 gridPlace(uint id) { return float2(id % (gridSquares + 1), id / (gridSquares + 1)) / float(gridSquares); }

static float4 gridPosition(float3 view, constant SkyUniforms &u) {
    return float4(view.xy / max(0.1, 1.0 + view.z) * u.viewport.z / (u.viewport.xy / 2.0), 0.0, 1.0);
}

struct SurveyOut { float4 position [[position]]; float2 texture; float3 kept; };

// The corners of the squares move exactly as stars there would, so the image stays in place among them.
// `place` is the part of the image that belongs to this tile - left, top, side - and the strength of the whole survey.
vertex SurveyOut surveyVertex(uint id [[vertex_id]], constant float3 *corners [[buffer(1)]], constant float4 &place [[buffer(2)]], constant SkyUniforms &u [[buffer(0)]],
                              texture2d<float> passed [[texture(1)]]) {
    float3 direction = (u.fromICRS * float4(normalize(corners[id] + u.observer.xyz), 0.0)).xyz;
    if (u.sky.y > 0.0) direction = raise(direction, refraction(altitudeOf(direction)));
    float3 kept = u.air.x > 0.0 ? airPassed(altitudeOf(direction), passed) : float3(1.0);
    return { gridPosition((u.toView * float4(direction, 0.0)).xyz, u), place.xy + gridPlace(id) * place.z, kept * place.w };
}

// The screen shows 1 - exp(-light), so the image is turned around first and comes out with its own colours on a dark night.
fragment float4 surveyFragment(SurveyOut in [[stage_in]], texture2d<float> image [[texture(0)]]) {
    constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(4));
    return float4(-log(1.0 - 0.985 * image.sample(smooth, in.texture).rgb) * in.kept, 0.0);
}

struct GridOut { float4 position [[position]]; float2 texture; };

vertex GridOut gridVertex(uint id [[vertex_id]], constant float3 *corners [[buffer(1)]], constant SkyUniforms &u [[buffer(0)]]) {
    float3 direction = (u.fromICRS * float4(corners[id], 0.0)).xyz;
    if (u.sky.y > 0.0) direction = raise(direction, refraction(altitudeOf(direction)));
    return { gridPosition((u.toView * float4(direction, 0.0)).xyz, u), gridPlace(id) };
}

fragment float4 artFragment(GridOut in [[stage_in]], constant float4 &tint [[buffer(1)]], constant uint &slice [[buffer(2)]], texture2d_array<float> drawings [[texture(0)]]) {
    constexpr sampler smooth(filter::linear, mip_filter::linear, max_anisotropy(4));
    return float4(tint.rgb * drawings.sample(smooth, in.texture, slice).r, 0.0);
}

// MARK: The finished picture

fragment float4 screenFragment(float4 position [[position]], constant SkyUniforms &u [[buffer(0)]], texture2d<float> light [[texture(0)]]) {
    float3 colour = 1.0 - exp(-max(light.read(uint2(position.xy)).rgb, 0.0));
    // Hides the steps between neighbouring dark tones.
    colour = max(colour + ditherOf(position.xy) * 0.0045 * sqrt(colour + 0.0004), 0.0);
    return forNight(float4(colour, 1.0), u);
}

static float skyGridLine(float3 direction, float step, float pixel) {
    float across = length(direction.xy);
    float s = step * M_PI_F / 180.0;
    float latitude = atan2(direction.z, across), longitude = atan2(direction.y, direction.x);
    float toParallel = abs(latitude - round(latitude / s) * s) / pixel;
    float toMeridian = abs(longitude - round(longitude / s) * s) * across / pixel;
    // Meridians bunch up at the poles, so fade them there.
    float meridian = (1.0 - smoothstep(0.4, 1.4, toMeridian)) * smoothstep(4.0, 24.0, s * across / pixel);
    return max(1.0 - smoothstep(0.4, 1.4, toParallel), meridian);
}

fragment float4 gridFragment(float4 position [[position]], constant SkyUniforms &u [[buffer(0)]], texture2d<float> light [[texture(1)]]) {
    float3 direction = frameDirection(position.xy, u);
    float pixel = pixelAngle(position.xy, u);
    float4 colour = float4(0.0);
    if (u.grid.x > 0.0) colour = float4(0.30, 0.62, 0.50, 1.0) * 0.30 * skyGridLine(direction, u.grid.x, pixel);
    if (u.grid.y > 0.0) {
        float3 geometric = direction;
        if (u.sky.y > 0.0) {
            float altitude = altitudeOf(direction);
            geometric = raise(direction, -refraction(altitude - refraction(altitude)));
        }
        colour = max(colour, float4(0.28, 0.48, 0.95, 1.0) * 0.34 * skyGridLine((u.toEquatorial * float4(geometric, 0.0)).xyz, u.grid.y, pixel));
    }
    colour *= aboveGround(position, light);
    if (u.grid.z > 0.0) colour = max(colour, float4(0.45, 0.60, 0.50, 1.0) * 0.5 * (1.0 - smoothstep(0.5, 1.6, abs(altitudeOf(direction)) / pixel)));
    return forNight(colour, u);
}

// MARK: Labels

struct SkyLabelOut { float4 position [[position]]; float2 texture; float4 colour [[flat]]; };

vertex SkyLabelOut skyLabelVertex(uint id [[vertex_id]], constant float4 *label [[buffer(1)]], constant SkyUniforms &u [[buffer(0)]]) {
    float2 corner = float2(id & 1, id >> 1); // label[0]: x, y, width, height in pixels
    return { toScreen(label[0].xy + corner * label[0].zw, u), corner, label[1] };
}

// With a soft dark edge, so that names can be read in front of bright clouds and by day.
fragment float4 skyLabelFragment(SkyLabelOut in [[stage_in]], constant SkyUniforms &u [[buffer(0)]], texture2d<float> text [[texture(0)]]) {
    constexpr sampler smooth(filter::linear, address::clamp_to_edge);
    float2 step = 0.9 * u.viewport.w / float2(text.get_width(), text.get_height());
    float shadow = 0.0;
    for (int i = 0; i < 8; i++) {
        float angle = float(i) * M_PI_F / 4.0;
        shadow += text.sample(smooth, in.texture + float2(cos(angle), sin(angle)) * step).r;
    }
    float letter = text.sample(smooth, in.texture).r;
    shadow = min(shadow / 4.0, 1.0) * 0.5 * in.colour.a;
    float4 colour = in.colour * letter;
    return forNight(float4(colour.rgb, colour.a + shadow * (1.0 - colour.a)), u);
}

// MARK: Constellation lines and borders

struct LineOut {
    float4 position [[position]];
    float across; // pixels from the middle of the line
    float4 colour [[flat]];
};

// Each instance is one piece of line between two directions. Refraction bends it as it bends the stars.
vertex LineOut lineVertex(uint id [[vertex_id]], uint piece [[instance_id]], constant float3 *ends [[buffer(1)]],
                          constant float4 &colour [[buffer(2)]], constant SkyUniforms &u [[buffer(0)]]) {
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
    float2 corner = skyCorner(id);
    out.across = corner.y * (u.viewport.w + 1.0);
    float2 point = pixel[corner.x > 0.0 ? 1 : 0] + float2(-along.y, along.x) / size * out.across;
    out.position = float4(point / (u.viewport.xy / 2.0), 0.0, 1.0);
    return out;
}

fragment float4 lineFragment(LineOut in [[stage_in]], constant SkyUniforms &u [[buffer(0)]], texture2d<float> light [[texture(1)]]) {
    float half_width = 0.5 * u.viewport.w;
    float cover = (1.0 - smoothstep(half_width - 0.5, half_width + 0.5, abs(in.across))) * in.colour.a * aboveGround(in.position, light);
    return forNight(float4(in.colour.rgb * cover, cover), u);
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

vertex MarkOut markVertex(uint id [[vertex_id]], uint index [[instance_id]], constant Mark *marks [[buffer(1)]], constant SkyUniforms &u [[buffer(0)]]) {
    Mark m = marks[index];
    float2 offset = skyCorner(id) * (m.place.zw + 7.0 * u.viewport.w);
    float s = sin(m.style.x), c = cos(m.style.x);
    float2 turned = float2(offset.x * c - offset.y * s, offset.x * s + offset.y * c); // y up
    return { toScreen(m.place.xy + float2(turned.x, -turned.y), u), offset, m.place.zw, m.style.y, m.colour };
}

// Kinds: 0 outline, 1 dashed outline, 2 outline with a cross inside, 3 outline with four ticks outside.
fragment float4 markFragment(MarkOut in [[stage_in]], constant SkyUniforms &u [[buffer(0)]], texture2d<float> behind [[texture(1)]]) {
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
    light *= in.colour.a * aboveGround(in.position, behind);
    return forNight(float4(in.colour.rgb * light, light), u);
}
