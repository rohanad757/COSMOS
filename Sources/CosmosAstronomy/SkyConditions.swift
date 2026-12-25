import CosmosCore
import Foundation
import simd

/// How bright a clear sky is at one moment, and what can be seen in it. Directions have x north, y west and z up.
public struct SkyConditions: Sendable {
    public let atmosphere: SkyAtmosphere
    public let sun: SIMD3<Double>, moon: SIMD3<Double>
    /// Degrees, without refraction.
    public let sunAltitude: Double, moonAltitude: Double
    /// The part of the Sun's light that the Moon lets past. Below 1 only during a solar eclipse.
    public let sunShare: Double
    /// The Moon's light compared with the Sun's.
    public let moonShare: Double
    /// cd/m² overhead on a moonless night: airglow, zodiacal light and faint stars, and artificial light.
    public let naturalLight: Double, artificialLight: Double

    /// cd/m² from magnitudes per square arcsecond.
    public static func luminance(magnitudesPerSquareArcsecond value: Double) -> Double { 10.8e4 * pow(10, -0.4 * value) }

    /// Nil without a location, because then there is no horizon and no air.
    /// `sunlightOnMoon` is below 1 during a lunar eclipse.
    public init?(_ snapshot: SkySnapshot, atmosphere: SkyAtmosphere, darkness: SkyDarkness, sunlightOnMoon: Double = 1) {
        guard let toHorizontal = snapshot.frame.toHorizontal, let sun = snapshot.bodies.first(where: { $0.body == .sun }),
              let moon = snapshot.bodies.first(where: { $0.body == .moon }) else { return nil }
        let toSun = toHorizontal * sun.direction, toMoon = toHorizontal * moon.direction
        self.init(atmosphere: atmosphere, sun: toSun, moon: toMoon, sunShare: Self.uncovered(sun, by: moon),
                  // A crescent too thin for the formula gives almost no light.
                  moonShare: max(2e-5, sunlightOnMoon) * pow(10, -0.4 * ((moon.magnitude ?? -4) + 26.74)), darkness: darkness)
    }

    init(atmosphere: SkyAtmosphere, sun: SIMD3<Double>, moon: SIMD3<Double>, sunShare: Double, moonShare: Double, darkness: SkyDarkness) {
        self.atmosphere = atmosphere
        self.sun = sun
        self.moon = moon
        sunAltitude = asin(min(1, max(-1, sun.z))) * 180 / .pi
        moonAltitude = asin(min(1, max(-1, moon.z))) * 180 / .pi
        // During a total eclipse light still comes from outside the shadow.
        self.sunShare = max(5e-4, sunShare)
        self.moonShare = moonShare
        naturalLight = Self.luminance(magnitudesPerSquareArcsecond: 22)
        artificialLight = Self.luminance(magnitudesPerSquareArcsecond: darkness.zenithBrightness) - naturalLight
        meanLuminance = 0
        let ground = Self.nightIlluminance * SIMD2(naturalLight, artificialLight)
        illuminance = atmosphere.skyIlluminance(sunAltitude: sunAltitude) * self.sunShare + atmosphere.skyIlluminance(sunAltitude: moonAltitude) * moonShare
            + Self.naturalColour * ground.x + Self.artificialColour * ground.y
        meanLuminance = SkyAtmosphere.brightness(illuminance) / .pi
    }

    /// The share of the Sun's disc that the Moon leaves uncovered.
    static func uncovered(_ sun: BodyPosition, by moon: BodyPosition) -> Double {
        uncovered(separation: 2 * asin(min(1, simd_distance(sun.direction, moon.direction) / 2)) * 180 / .pi, disc: sun.angularDiameter / 2, cover: moon.angularDiameter / 2)
    }

    /// All angles in degrees.
    static func uncovered(separation d: Double, disc a: Double, cover c: Double) -> Double {
        if d >= a + c { return 1 }
        if d <= abs(a - c) { return c >= a ? 0 : 1 - c * c / (a * a) }
        let x = acos((d * d + a * a - c * c) / (2 * d * a)), y = acos((d * d + c * c - a * a) / (2 * d * c))
        return 1 - (a * a * (x - sin(2 * x) / 2) + c * c * (y - sin(2 * y) / 2)) / (.pi * a * a)
    }

    // MARK: Brightness of the sky

    /// Linear RGB with a brightness of 1.
    public static let naturalColour = SIMD3(0.88, 1.02, 1.17) / SkyAtmosphere.brightness(SIMD3(0.88, 1.02, 1.17))
    public static let artificialColour = SIMD3(1.45, 0.95, 0.55) / SkyAtmosphere.brightness(SIMD3(1.45, 0.95, 0.55))

    /// Natural light grows towards the horizon, where one looks through more of the glowing air; artificial light much more so.
    /// Rounded shapes of measured skies; `up` is the sine of the altitude. Sky.metal has the same formulas.
    static func natural(up: Double) -> Double { 1 + 0.8 * pow(1 - up, 4) }
    static func artificial(up: Double) -> Double { 1 + 5 * exp(-up * 5) }
    /// Lux on the ground for 1 cd/m² overhead.
    private static let nightIlluminance: SIMD2<Double> = {
        (0..<200).reduce(into: SIMD2.zero) { sum, step in
            let up = (Double(step) + 0.5) / 200
            sum += SIMD2(natural(up: up), artificial(up: up)) * (2 * .pi * up / 200)
        }
    }()

    /// Lux per colour on level ground from the whole sky, without direct light from the Sun and Moon.
    public private(set) var illuminance: SIMD3<Double>
    /// cd/m², averaged over the sky as the ground sees it.
    public private(set) var meanLuminance: Double

    /// Lux per colour on level ground directly from the Sun and Moon.
    public var directIlluminance: SIMD3<Double> {
        func direct(_ altitude: Double, _ share: Double) -> SIMD3<Double> {
            // The disc is half a degree wide, so it sets gradually.
            let up = sin(max(0, altitude + 0.8) * .pi / 180)
            return altitude < -0.8 ? .zero : atmosphere.transmittance(altitude: altitude) * (up * share * SkyAtmosphere.solarIlluminance)
        }
        return direct(sunAltitude, sunShare) + direct(moonAltitude, moonShare)
    }

    /// cd/m² per colour.
    public func luminance(toward direction: SIMD3<Double>) -> SIMD3<Double> {
        let altitude = asin(min(1, max(-1, direction.z))) * 180 / .pi, up = max(0, direction.z)
        func scattered(_ light: SIMD3<Double>, _ lightAltitude: Double) -> SIMD3<Double> {
            let a = SIMD2(light.x, light.y), b = SIMD2(direction.x, direction.y), size = simd_length(a) * simd_length(b)
            let azimuth = size < 1e-9 ? 0 : acos(min(1, max(-1, simd_dot(a, b) / size))) * 180 / .pi
            return atmosphere.luminance(sunAltitude: lightAltitude, altitude: altitude, azimuth: azimuth)
        }
        return scattered(sun, sunAltitude) * sunShare + scattered(moon, moonAltitude) * moonShare
            + Self.naturalColour * (naturalLight * Self.natural(up: up)) + Self.artificialColour * (artificialLight * Self.artificial(up: up))
    }

    /// Colours as an eye sees them: bluish in faint light, where it uses its rods. The strength is chosen, not measured. As in Sky.metal.
    public static func asSeen(_ light: SIMD3<Double>, luminance: Double) -> SIMD3<Double> {
        let x = min(1, max(0, (log10(max(luminance, 1e-6)) + 2.6) / 2.9)), rods = (1 - x * x * (3 - 2 * x)) * 0.72
        return light * (1 - rods) + SIMD3(0.62, 0.98, 2.31) * (SkyAtmosphere.brightness(light) * rods)
    }

    // MARK: What can be seen

    /// The magnitude of the faintest star that an eye sees on a sky of this luminance, before the air takes its part.
    /// Hecht (1947) with the numbers of Schaefer (1993), Vistas in Astronomy 36, 311. Sky.metal has the same formula.
    public static func faintestMagnitude(onLuminance luminance: Double) -> Double {
        let nanolamberts = luminance / 3.183e-6
        let (c, k) = nanolamberts < 1_500 ? (pow(10, -9.80), pow(10, -1.90)) : (pow(10, -8.35), pow(10, -5.90))
        return -16.57 - 2.5 * log10(c * pow(1 + (k * nanolamberts).squareRoot(), 2))
    }

    /// Magnitudes lost in the air. Degrees.
    public func extinction(altitude: Double) -> Double { -2.5 * log10(max(1e-6, SkyAtmosphere.brightness(atmosphere.transmittance(altitude: altitude)))) }

    /// The catalogue magnitude of the faintest star an eye can see there: brightness of the sky and loss in the air together.
    public func faintestMagnitude(toward direction: SIMD3<Double>) -> Double {
        Self.faintestMagnitude(onLuminance: SkyAtmosphere.brightness(luminance(toward: direction))) - extinction(altitude: asin(min(1, max(-1, direction.z))) * 180 / .pi)
    }

    // MARK: Showing it

    /// How bright the average sky is on screen: 0 is black and 1 the beginning of white. The real range, from a dark night to noon,
    /// is one to thirty million, which no screen has. As an eye or camera does, the picture adapts, and keeps nights darker than days.
    public var screenBrightness: Double {
        let points = [(-4.0, 0.0065), (-3.0, 0.010), (-2.0, 0.013), (-1.0, 0.028), (0.0, 0.065), (1.0, 0.13), (2.0, 0.20), (3.0, 0.27), (4.5, 0.36)]
        let x = min(4.5, max(-4, log10(meanLuminance)))
        let next = points.firstIndex { $0.0 >= x && $0.0 > -4 } ?? points.count - 1, (a, b) = (points[next - 1], points[next])
        return exp(log(a.1) + (log(b.1) - log(a.1)) * (x - a.0) / (b.0 - a.0))
    }

    /// Multiplies cd/m² to give brightness on screen.
    public var exposure: Double { screenBrightness / meanLuminance }

    /// Where the Sun and Moon stand in the table of skies, 0 to 1, or nil when they add no light.
    public var sunSlice: Double? { sunAltitude > -18 ? SkyAtmosphere.slice(ofSunAltitude: sunAltitude) / Double(SkyAtmosphere.size.sun - 1) : nil }
    public var moonSlice: Double? { moonAltitude > -18 ? SkyAtmosphere.slice(ofSunAltitude: moonAltitude) / Double(SkyAtmosphere.size.sun - 1) : nil }

    /// 1 on a dark night, 0 when daylight hides the stars. For names and lines, which have no brightness of their own.
    public var starlight: Double {
        let x = min(1, max(0, (0.5 - log10(meanLuminance)) / 2.2)) // from 3 cd/m², shortly after sunset, to 0.02
        return x * x * (3 - 2 * x)
    }
}
