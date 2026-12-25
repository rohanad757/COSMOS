import Foundation
import simd

/// The shape of a galaxy, rebuilt from published measurements. Not a picture: nobody has seen the Milky Way from outside,
/// and Andromeda only from one side.
///
/// All lengths are kiloparsecs, on the galaxy's own axes: z is perpendicular to the disc.
public struct GalaxyModel: Sendable {
    public let place: DistantPlace
    /// From ICRS axes to the galaxy's.
    public let toDisc: simd_double3x3
    /// Nothing is drawn outside this radius.
    public let radius: Double
    /// How bright the disc shines at a point, for each kind of matter, seen from above. 1 is the old disc's value in the middle.
    public struct Light: Equatable, Sendable {
        public var old: Double, young: Double, dust: Double
    }
    /// The bulge: a flattened ball of old stars, or a bar if it is longer one way.
    public struct Bulge: Sendable {
        /// Scale lengths along the long, short and vertical axis.
        public let scale: SIMD3<Double>
        /// Degrees from the x axis to the long axis.
        public let angle: Double
        public let brightness: Double
    }
    public let bulge: Bulge
    /// Scale heights of old stars, young stars and dust.
    public let heights: SIMD3<Double>
    private let light: @Sendable (Double, Double) -> Light

    public func light(x: Double, y: Double) -> Light {
        let edge = hypot(x, y) / radius
        guard edge < 1 else { return Light(old: 0, young: 0, dust: 0) }
        // The data end before the galaxy does, so it fades out.
        let fade = 1 - Self.smooth((edge - 0.75) / 0.25), light = light(x, y)
        return Light(old: light.old * fade, young: light.young * fade, dust: light.dust * fade)
    }

    /// Starlight around a point, for the exposure: of the disc and of the bulge.
    public func surroundings(at p: SIMD3<Double>) -> (disc: Double, bulge: Double) {
        let a = bulge.angle * .pi / 180, turned = SIMD3(p.x * cos(a) + p.y * sin(a), p.y * cos(a) - p.x * sin(a), p.z)
        return (light(x: p.x, y: p.y).old * exp(-abs(p.z) / (3 * heights.x)), bulge.brightness * exp(-1.7 * simd_length(turned / bulge.scale)))
    }

    private static func smooth(_ x: Double) -> Double { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }

    // MARK: Milky Way

    /// A spiral arm as measured from its young stars: Reid et al. 2019, table 2.
    /// Azimuths in degrees around the centre: 0 towards the Sun, growing in the direction in which the galaxy turns.
    public struct Arm: Sendable {
        public let name: String
        /// Where stars were measured. Beyond, the arm is continued with the same pitch.
        public let measured: ClosedRange<Double>
        /// The arm bends here.
        let kink: (azimuth: Double, radius: Double)
        /// Degrees; before and after the kink.
        let pitch: (before: Double, after: Double)
        /// Kiloparsecs, one standard deviation.
        let width: Double

        public func radius(at azimuth: Double) -> Double {
            let pitch = azimuth <= kink.azimuth ? pitch.before : pitch.after
            return kink.radius * exp(-(azimuth - kink.azimuth) * .pi / 180 * tan(pitch * .pi / 180))
        }
    }

    public static let arms = [
        Arm(name: "Norma", measured: 5...54, kink: (18, 4.46), pitch: (-1.0, 19.5), width: 0.14),
        Arm(name: "Scutum–Centaurus", measured: 0...104, kink: (23, 4.91), pitch: (14.1, 12.1), width: 0.23),
        Arm(name: "Sagittarius–Carina", measured: 2...97, kink: (24, 6.04), pitch: (17.1, 1.0), width: 0.27),
        Arm(name: "Local", measured: -8...34, kink: (9, 8.26), pitch: (11.4, 11.4), width: 0.31),
        Arm(name: "Perseus", measured: -23...115, kink: (40, 8.87), pitch: (10.3, 8.7), width: 0.35),
        Arm(name: "Outer", measured: -16...71, kink: (18, 12.24), pitch: (3.0, 9.4), width: 0.65),
    ]

    /// x points from the Sun to the centre, y in the direction in which the Sun moves, z to the galactic north pole.
    public static let milkyWay: GalaxyModel = {
        // The pole and zero longitude of galactic coordinates (IAU 1958, on ICRS axes as used by Hipparcos).
        let radians = Double.pi / 180
        func direction(_ ra: Double, _ dec: Double) -> SIMD3<Double> {
            SIMD3(cos(dec * radians) * cos(ra * radians), cos(dec * radians) * sin(ra * radians), sin(dec * radians))
        }
        let north = direction(192.859_48, 27.128_25), centre = direction(266.404_99, -28.936_17)
        let x = simd_normalize(centre - north * simd_dot(centre, north))
        return GalaxyModel(
            place: .milkyWay, toDisc: simd_double3x3(rows: [x, simd_cross(north, x), north]), radius: 18,
            // Long bar 28° to 33° from the line to the Sun, its nearer end on the side of positive longitude; 5.0 kpc to either side.
            bulge: Bulge(scale: SIMD3(1.5, 0.55, 0.4), angle: -30, brightness: 9), heights: SIMD3(0.3, 0.1, 0.08)) { x, y in
                let r = hypot(x, y), azimuth = atan2(y, -x) * 180 / .pi
                var arm = 0.0
                for one in arms {
                    // Continued to half a turn beyond the measured part, and fading there.
                    for turn in [-360.0, 0, 360] {
                        let a = azimuth + turn, beyond = max(one.measured.lowerBound - a, a - one.measured.upperBound, 0)
                        guard beyond < 180 else { continue }
                        // On the inner side of the arm the real width is about the same as on the outer one.
                        let away = (r - one.radius(at: a)) / (one.width * (r > 10 ? 1.2 : 1) + 0.12)
                        arm += exp(-away * away / 2) * (1 - smooth((beyond - 100) / 80)) * (one.name == "Local" ? 0.6 : 1)
                    }
                }
                let inner = smooth((r - 2.8) / 1.2) // the bar has swept the middle clear of young stars
                let disc = exp(-r / 2.6)
                let young = arm * inner * exp(-r / 5) * 0.8
                return Light(old: disc * (0.75 + 0.45 * min(arm, 1.5) * inner), young: young, dust: (0.25 + 0.9 * min(arm, 1.5)) * inner * exp(-r / 6))
            }
    }()

    // MARK: Andromeda

    /// x points along the long axis of its outline in the sky, z is perpendicular to the disc.
    public static let andromeda: GalaxyModel = {
        let radians = Double.pi / 180, place = DistantPlace.andromeda.astrometry
        let (ra, dec) = (place.rightAscension * radians, place.declination * radians)
        let sight = SIMD3(cos(dec) * cos(ra), cos(dec) * sin(ra), sin(dec))
        let east = SIMD3(-sin(ra), cos(ra), 0), north = SIMD3(-sin(dec) * cos(ra), -sin(dec) * sin(ra), cos(dec))
        let axis = 35 * radians, tilt = 78 * radians // OpenNGC; Braun et al. 2009
        let long = north * cos(axis) + east * sin(axis)
        // The north-western half of the disc is the nearer one.
        let far = (east * cos(axis) - north * sin(axis)) * cos(tilt) + sight * sin(tilt)
        return GalaxyModel(
            place: .andromeda, toDisc: simd_double3x3(rows: [long, far, simd_cross(long, far)]), radius: 26,
            bulge: Bulge(scale: SIMD3(0.75, 0.65, 0.5), angle: 0, brightness: 16), heights: SIMD3(0.35, 0.12, 0.1)) { x, y in
                let r = hypot(x, y)
                // Rings of young stars and dust at 10 and 14 kpc. The spiral arms between them are not known well enough to draw.
                func ring(_ radius: Double, _ width: Double) -> Double { exp(-pow((r - radius) / width, 2) / 2) }
                let rings = ring(10, 0.9) + 0.4 * ring(14, 1.1)
                return Light(old: exp(-r / 5.3) * (1 + 0.15 * rings), young: 0.13 * rings + 0.03 * exp(-r / 8), dust: 0.5 * rings + 0.15 * exp(-r / 9))
            }
    }()
}
