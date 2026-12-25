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
        /// Holds only how places differ from the body's mean, which is 0.5. The body's colour is applied to it.
        public var isRelative: Bool
        public init(name: String, centreLongitude: Double, isPlanetographic: Bool, hasBlueAir: Bool = false, isRelative: Bool = false) {
            self.name = name
            self.centreLongitude = centreLongitude
            self.isPlanetographic = isPlanetographic
            self.hasBlueAir = hasBlueAir
            self.isRelative = isRelative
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
        /// How bright it looks to the camera while it is too small to have a size. Nil shows a plain dot.
        public var magnitude: Double?
        /// How light falls off towards the edge: the exponent of Minnaert's law, 1 for a matt ball.
        public var limbDarkening = 1.0
        /// Reflects light as the Moon's dust does.
        public var isDusty = false
        /// Light on the night side compared with full sunlight, as shown: the Moon in the light of Earth.
        public var nightLight = 0.0
        /// Kilometres to the Sun, on ICRS axes. Zero for the Sun, which shines by itself.
        public var toSun: SIMD3<Double>
        /// A ball that can come between the body and the Sun: kilometres from the body's centre, and its radius.
        public var shadowCaster: (centre: SIMD3<Double>, radius: Double)?
        public var rings: [Ring]
        /// The radii between which the renderer's scan of the rings applies, in equatorial radii.
        public var ringScan: ClosedRange<Double>?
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

    /// Many satellites around Earth, drawn as points that are not to scale.
    public struct Swarm: Sendable {
        /// Changes whenever `states` does, so that they are only sent to the GPU when needed.
        public var version: Int
        /// Two for each satellite: the place in kilometres from Earth's centre with its kind (0 ordinary, 1 emphasised, negative hidden),
        /// then the velocity in kilometres per second.
        public var states: [SIMD4<Float>]
        /// Seconds since the moment of `states`. A few at most: the way from there is only estimated.
        public var age: Double
        /// From the satellites' axes to ICRS.
        public var toSky: simd_double3x3
        /// Kilometres from the camera to Earth's centre.
        public var centre: SIMD3<Double>
        /// A unit vector on the satellites' axes.
        public var toSun: SIMD3<Double>

        public init(version: Int, states: [SIMD4<Float>], age: Double, toSky: simd_double3x3, centre: SIMD3<Double>, toSun: SIMD3<Double>) {
            self.version = version
            self.states = states
            self.age = age
            self.toSky = toSky
            self.centre = centre
            self.toSun = toSun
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
    /// About the faintest that an eye can see from a very dark place. Raising it is like a longer exposure.
    public static let eyeLimit = 6.5
    /// Close to what the bundled catalogue offers; it is complete only down to 7.3 to 9, depending on the part of the sky.
    public static let longExposureLimit = 10.0
    public var faintestStar = Self.eyeLimit
    /// The camera's place in light-years from the Sun. Zero shows the stars as they stand around the Sun.
    public var fromSun = SIMD3<Double>.zero
    /// 0 to 1: how much of the Milky Way as seen from the solar system shows.
    public var milkyWay = 0.0
    /// 0 to 1, for stars whose distance is unknown.
    public var unplacedStars = 1.0
    public var galaxies: [Galaxy] = []
    public var satellites: Swarm?

    public init(toView: simd_double3x3, solarRadius: Double) {
        self.toView = toView
        self.solarRadius = solarRadius
    }
}
