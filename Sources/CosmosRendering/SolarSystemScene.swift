import CoreGraphics
import simd

/// One picture of the solar system. Everything is placed relative to the camera, so that Float32 on the GPU is precise enough.
public struct SolarSystemScene: Sendable {
    public struct Ring: Sendable, Equatable {
        /// In equatorial radii.
        public var inner: Double, outer: Double
        public var opticalDepth: Double
        public init(inner: Double, outer: Double, opticalDepth: Double) {
            self.inner = inner
            self.outer = outer
            self.opticalDepth = opticalDepth
        }
    }

    public struct Surface: Sendable, Equatable {
        /// The map's name in the `SurfaceMapStore`.
        public var name: String
        /// Degrees east in the middle of the map.
        public var centreLongitude: Double
        public var isPlanetographic: Bool
        /// Adds a simple blue haze, for Earth.
        public var hasBlueAir: Bool
        public init(name: String, centreLongitude: Double, isPlanetographic: Bool, hasBlueAir: Bool = false) {
            self.name = name
            self.centreLongitude = centreLongitude
            self.isPlanetographic = isPlanetographic
            self.hasBlueAir = hasBlueAir
        }
    }

    public struct Body: Sendable {
        /// Kilometres from the camera, on ICRS axes.
        public var centre: SIMD3<Double>
        /// Kilometres.
        public var radius: Double, polarRadius: Double
        /// From ICRS axes to the body's own: x through the prime meridian, z through the north pole.
        public var toFixed: simd_double3x3
        /// Linear RGB.
        public var colour: SIMD3<Float>
        /// Kilometres to the Sun, on ICRS axes. Zero for the Sun, which shines by itself.
        public var toSun: SIMD3<Double>
        /// A ball that can come between the body and the Sun: kilometres from the body's centre, and its radius.
        public var shadowCaster: (centre: SIMD3<Double>, radius: Double)?
        public var rings: [Ring]
        /// Degrees between lines of latitude and longitude, or nil for none.
        public var gridStep: Double?
        /// Drawn as a dark disc with a glowing ring in `colour`. Its radius is that of the dark disc.
        public var isBlackHole = false
        /// Nil for a plain body in `colour`.
        public var surface: Surface?

        public init(centre: SIMD3<Double>, radius: Double, polarRadius: Double, toFixed: simd_double3x3, colour: SIMD3<Float>, toSun: SIMD3<Double>,
                    shadowCaster: (centre: SIMD3<Double>, radius: Double)? = nil, rings: [Ring] = [], gridStep: Double? = nil, surface: Surface? = nil) {
            self.centre = centre
            self.radius = radius
            self.polarRadius = polarRadius
            self.toFixed = toFixed
            self.colour = colour
            self.toSun = toSun
            self.shadowCaster = shadowCaster
            self.rings = rings
            self.gridStep = gridStep
            self.surface = surface
        }
    }

    public struct Path: Sendable {
        /// Kilometres from the camera on ICRS axes; w is the opacity.
        public var points: [SIMD4<Float>]
        /// Linear RGB.
        public var colour: SIMD3<Float>
        public init(points: [SIMD4<Float>], colour: SIMD3<Float>) {
            self.points = points
            self.colour = colour
        }
    }

    /// One of the shapes given to the renderer, seen from somewhere.
    public struct Galaxy: Sendable {
        public var shape: Int
        /// The camera's place in kiloparsecs, on the galaxy's axes.
        public var camera: SIMD3<Double>
        /// From ICRS axes to the galaxy's.
        public var toDisc: simd_double3x3
        public var opacity: Double
        /// How strongly light shows. Less is needed where much of it surrounds the camera.
        public var exposure: Double
        public init(shape: Int, camera: SIMD3<Double>, toDisc: simd_double3x3, opacity: Double, exposure: Double) {
            self.shape = shape
            self.camera = camera
            self.toDisc = toDisc
            self.opacity = opacity
            self.exposure = exposure
        }
    }

    /// From ICRS axes to the camera's: right, up and forward.
    public var toView: simd_double3x3
    public var bodies: [Body] = []
    public var paths: [Path] = []
    /// A ring around something small, in points.
    public var selection: (centre: CGPoint, radius: Double)?
    public var labels: [SkyScene.Label] = []
    public var solarRadius: Double
    public var faintestStar = 6.0
    /// The camera's place in light-years from the Sun. Zero shows the stars as they stand around the Sun.
    public var fromSun = SIMD3<Double>.zero
    /// 0 to 1, for stars whose distance is unknown.
    public var unplacedStars = 1.0
    public var galaxies: [Galaxy] = []

    public init(toView: simd_double3x3, solarRadius: Double) {
        self.toView = toView
        self.solarRadius = solarRadius
    }
}
