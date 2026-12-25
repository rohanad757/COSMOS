import Foundation
import simd

/// Direction of the north pole and angle of the prime meridian, as published by the IAU Working Group on Cartographic
/// Coordinates and Rotational Elements (2015 report). Read from NASA/NAIF's pck00011.tpc.
///
/// Left out: terms below 0.001° for Mars and all periodic terms for Jupiter's pole (at most 0.002°). Earth is not here; ERFA has it.
struct BodyRotation: Sendable {
    /// Degrees, and degrees per Julian century.
    let rightAscension: Double, rightAscensionRate: Double
    let declination: Double, declinationRate: Double
    /// Degrees at J2000, and degrees per day.
    let meridian: Double, meridianRate: Double
    /// An angle (degrees, degrees per century) whose sine is added to the right ascension and the meridian, and its cosine
    /// to the declination, each with its own factor in degrees.
    var terms: [(angle: Double, rate: Double, rightAscension: Double, declination: Double, meridian: Double)] = []
    /// Degrees per day squared.
    var meridianAcceleration = 0.0

    init(_ rightAscension: (Double, Double), _ declination: (Double, Double), _ meridian: (Double, Double)) {
        (self.rightAscension, rightAscensionRate) = rightAscension
        (self.declination, declinationRate) = declination
        (self.meridian, meridianRate) = meridian
    }

    /// Turns vectors on ICRS axes into the body's own axes: x through the prime meridian, z through the north pole.
    func toFixed(at time: Epoch<TDB>) -> simd_double3x3 {
        let days = time.secondsSinceJ2000 / 86_400, centuries = days / 36_525, radians = Double.pi / 180
        var ra = rightAscension + rightAscensionRate * centuries, dec = declination + declinationRate * centuries
        var w = (meridian + meridianRate * days + meridianAcceleration * days * days).truncatingRemainder(dividingBy: 360)
        for term in terms {
            let angle = (term.angle + term.rate * centuries).truncatingRemainder(dividingBy: 360) * radians
            ra += term.rightAscension * sin(angle)
            dec += term.declination * cos(angle)
            w += term.meridian * sin(angle)
        }
        return Self.aboutZ(w * radians) * Self.aboutX((90 - dec) * radians) * Self.aboutZ((90 + ra) * radians)
    }

    private static func aboutZ(_ a: Double) -> simd_double3x3 {
        simd_double3x3(rows: [SIMD3(cos(a), sin(a), 0), SIMD3(-sin(a), cos(a), 0), SIMD3(0, 0, 1)])
    }
    private static func aboutX(_ a: Double) -> simd_double3x3 {
        simd_double3x3(rows: [SIMD3(1, 0, 0), SIMD3(0, cos(a), sin(a)), SIMD3(0, -sin(a), cos(a))])
    }
}

extension SolarSystemBody {
    /// Nil for Earth, whose rotation is measured and comes from `EarthOrientation`.
    var rotation: BodyRotation? {
        switch self {
        case .sun: return BodyRotation((286.13, 0), (63.87, 0), (84.176, 14.1844))
        case .mercury:
            var r = BodyRotation((281.0103, -0.0328), (61.4155, -0.0049), (329.5988, 6.1385108))
            r.terms = [(174.7910857, 149_472.53587500003, 0, 0, 0.01067257), (349.5821714, 298_945.07175000006, 0, 0, -0.00112309),
                       (164.3732571, 448_417.60762500006, 0, 0, -0.0001104)]
            return r
        case .venus: return BodyRotation((272.76, 0), (67.16, 0), (160.20, -1.4813688))
        case .earth: return nil
        case .moon:
            var r = BodyRotation((269.9949, 0.0031), (66.5392, 0.0130), (38.3213, 13.17635815))
            r.meridianAcceleration = -1.4e-12
            r.terms = [
                (125.045, -1_935.5364525, -3.8787, 1.5419, 3.5610), (250.089, -3_871.072905, -0.1204, 0.0239, 0.1208),
                (260.008, 475_263.3328725, 0.0700, -0.0278, -0.0642), (176.625, 487_269.629985, -0.0172, 0.0068, 0.0158),
                (357.529, 35_999.0509575, 0, 0, 0.0252), (311.589, 964_468.49931, 0.0072, -0.0029, -0.0066),
                (134.963, 477_198.869325, 0, 0.0009, -0.0047), (276.617, 12_006.300765, 0, 0, -0.0046),
                (34.226, 63_863.5132425, 0, 0, 0.0028), (15.134, -5_806.6093575, -0.0052, 0.0008, 0.0052),
                (119.743, 131.84064, 0, 0, 0.0040), (239.961, 6_003.1503825, 0, 0, 0.0019),
                (25.053, 473_327.79642, 0.0043, -0.0009, -0.0044),
            ]
            return r
        case .mars:
            var r = BodyRotation((317.269202, -0.10927547), (54.432516, -0.05827105), (176.049863, 350.891982443297))
            r.terms = [(79.398797, 0.5042615, 0.419057, 0, 0), (166.325722, 0.5042615, 0, 1.591274, 0), (95.391654, 0.5042615, 0, 0, 0.584542)]
            return r
        case .jupiter: return BodyRotation((268.056595, -0.006499), (64.495303, 0.002413), (284.95, 870.536))
        case .saturn: return BodyRotation((40.589, -0.036), (83.537, -0.004), (38.90, 810.7939024))
        case .uranus: return BodyRotation((257.311, 0), (-15.175, 0), (203.81, -501.1600928))
        case .neptune:
            var r = BodyRotation((299.36, 0), (43.46, 0), (249.978, 541.1397757))
            r.terms = [(357.85, 52.316, 0.70, -0.51, -0.48)]
            return r
        case .pluto: return BodyRotation((132.993, 0), (-6.163, 0), (302.695, 56.3625225))
        }
    }

    /// Polar radius in kilometres, from the same report.
    public var polarRadius: Double {
        switch self {
        case .mercury: 2_438.26
        case .earth: 6_356.7519
        case .mars: 3_376.20
        case .jupiter: 66_854
        case .saturn: 54_364
        case .uranus: 24_973
        case .neptune: 24_341
        case .sun, .moon, .venus, .pluto: radius
        }
    }

    /// Sidereal rotation period in days, negative when the body turns against its orbit's direction as the IAU defines its pole.
    /// For the giant planets this is the rotation of the interior, not of the clouds.
    public var rotationPeriod: Double { 360 / (rotation?.meridianRate ?? 360.9856235) }

    /// What the body travels around. Nil for the Sun.
    public var parent: SolarSystemBody? { self == .sun ? nil : self == .moon ? .earth : .sun }

    /// Sidereal orbital period in days: JPL Solar System Dynamics, Planetary Physical Parameters. Nil for the Sun.
    public var orbitalPeriod: Double? {
        let year = 365.25
        return switch self {
        case .sun: nil
        case .moon: 27.321661
        case .mercury: 0.2408467 * year
        case .venus: 0.61519726 * year
        case .earth: 1.0000174 * year
        case .mars: 1.8808476 * year
        case .jupiter: 11.862615 * year
        case .saturn: 29.447498 * year
        case .uranus: 84.016846 * year
        case .neptune: 164.79132 * year
        case .pluto: 247.92065 * year
        }
    }

    /// The radii in kilometres that Resources/Space/saturn-rings.png covers: the C, B and A rings.
    public var ringScan: ClosedRange<Double>? { self == .saturn ? 74_491...136_770 : nil }

    /// Saturn's main rings, from the inside out. The other planets' rings are too thin and dark to show.
    public var rings: [RingBand] {
        // Edges: NASA/NSSDCA Saturnian Rings Fact Sheet. Each ring has one typical value from the range given there; the
        // real rings are far more finely divided. The Encke gap is 325 km wide.
        self != .saturn ? [] : [
            RingBand(name: "C ring", inner: 74_658, outer: 91_975, opticalDepth: 0.12),
            RingBand(name: "B ring", inner: 91_975, outer: 117_507, opticalDepth: 1.5),
            RingBand(name: "Cassini Division", inner: 117_507, outer: 122_340, opticalDepth: 0.07),
            RingBand(name: "A ring", inner: 122_340, outer: 133_410, opticalDepth: 0.65),
            RingBand(name: "A ring, outer part", inner: 133_735, outer: 136_780, opticalDepth: 0.55),
        ]
    }
}

/// A flat ring in the plane of the equator. Kilometres from the planet's centre.
public struct RingBand: Equatable, Sendable {
    public let name: String
    public let inner: Double
    public let outer: Double
    /// How much light it blocks: a share of exp(-opticalDepth) passes straight through.
    public let opticalDepth: Double
}
