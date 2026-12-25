import simd

/// A black hole without spin, seen by someone who hovers beside it. Lengths are in GM/c², so the horizon is at 2.
public struct BlackHoleScene: Equatable, Sendable {
    public static let distances = 4.0...60.0

    /// Degrees around the hole and above the plane of the disc.
    public var longitude = 20.0
    public var latitude = 10.0
    public var distance = 28.0
    /// Degrees from the top to the bottom of the picture.
    public var fieldOfView = 60.0
    public var bendsLight = true
    public var showsDisc = true
    /// Whether the motion of the gas and gravity change the colour and brightness of its light.
    public var showsShift = true
    public var showsGrid = false
    public var discEdges = 6.0...20.0
    /// Kelvin, where the disc is hottest.
    public var temperature = 7_000.0
    /// Of the disc, for the same formula as the one in the shader.
    public var greatestFlux: Double

    public init(greatestFlux: Double) { self.greatestFlux = greatestFlux }

    public var outward: SIMD3<Double> { SkyCamera.direction(longitude: longitude, latitude: latitude) }

    /// Right, up and forward. The hole is always in the middle.
    public var axes: (right: SIMD3<Double>, up: SIMD3<Double>, forward: SIMD3<Double>) {
        let l = longitude * .pi / 180, right = SIMD3(-sin(l), cos(l), 0), forward = -outward
        return (right, simd_cross(right, forward), forward)
    }

    public mutating func turn(right: Double, up: Double) {
        longitude = (longitude + right).truncatingRemainder(dividingBy: 360)
        latitude = min(89, max(-89, latitude + up))
    }

    public mutating func zoom(by factor: Double) {
        distance = min(Self.distances.upperBound, max(Self.distances.lowerBound, distance / factor))
    }
}

/// Light from a distant source bent by a mass in front of it. Lengths are in Einstein radii.
public struct LensScene: Equatable, Sendable {
    public var isGalaxy = true
    /// The ratio of the galaxy's axes.
    public var roundness = 0.8
    public var bendsLight = true
    public var showsLens = true
    public var showsRing = false
    public var marksSource = true
    /// x right, y up.
    public var source = SIMD2(0.12, 0.08)
    public var sourceSize = 0.16
    /// Einstein radii from the top to the bottom of the picture.
    public var height = 4.6

    public init() {}
}
