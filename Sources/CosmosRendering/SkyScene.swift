import CoreGraphics
import simd

/// One picture of the sky. Positions are in points from the top left.
public struct SkyScene: Sendable {
    /// Clear air in front of the sky. Directions are in the camera's frame.
    public struct Air: Sendable, Equatable {
        /// Multiplies cd/m² to give brightness on screen, where 1 begins to be overexposed.
        public var exposure: Double
        /// cd/m² overhead without Sun and Moon.
        public var naturalLight: Double, artificialLight: Double
        public var sun: SIMD3<Double>, moon: SIMD3<Double>
        /// The Sun's light compared with full sunlight, and the Moon's compared with the Sun's.
        public var sunShare: Double, moonShare: Double
        /// Where each stands in the table of skies, from 0 to 1, or nil when it adds no light.
        public var sunSlice: Double?, moonSlice: Double?
        /// How much of its light reaches the picture. A telescope makes the sky darker the more it enlarges.
        public var share = 1.0

        public init(exposure: Double, naturalLight: Double, artificialLight: Double, sun: SIMD3<Double>, moon: SIMD3<Double>,
                    sunShare: Double, moonShare: Double, sunSlice: Double?, moonSlice: Double?) {
            self.exposure = exposure
            self.naturalLight = naturalLight
            self.artificialLight = artificialLight
            self.sun = sun
            self.moon = moon
            self.sunShare = sunShare
            self.moonShare = moonShare
            self.sunSlice = sunSlice
            self.moonSlice = moonSlice
        }
    }

    /// A photo of the surroundings.
    public struct Landscape: Sendable, Equatable {
        /// Degrees above the horizon of its upper and lower edge.
        public var highest: Double, lowest: Double
        /// Degrees of azimuth of its left edge.
        public var turn: Double
        /// Turns the photo's brightness into the share of light that such ground reflects.
        public var reflection: Double

        public init(highest: Double, lowest: Double, turn: Double, reflection: Double) {
            self.highest = highest
            self.lowest = lowest
            self.turn = turn
            self.reflection = reflection
        }
    }

    /// The Sun, Moon or a planet at its size on screen.
    public struct Globe: Sendable {
        /// Seen by a camera that looks straight at it.
        public var body: SolarSystemScene.Body
        public var toView: simd_double3x3
        public var centre: CGPoint
        /// Points per radian there.
        public var focal: Double
        /// Multiplies its light. Linear RGB.
        public var tint: SIMD3<Double>
        /// The vertical on screen, y up, and how much refraction flattens the disc along it: 0 for not at all.
        public var vertical: SIMD2<Double>, flattening: Double

        public init(body: SolarSystemScene.Body, toView: simd_double3x3, centre: CGPoint, focal: Double, tint: SIMD3<Double>, vertical: SIMD2<Double>, flattening: Double) {
            self.body = body
            self.toView = toView
            self.centre = centre
            self.focal = focal
            self.tint = tint
            self.vertical = vertical
            self.flattening = flattening
        }
    }

    public struct Sprite: Sendable, Equatable {
        public enum Kind: Int, Sendable {
            /// A point of light as bright as a star. `strength` is the light in its middle.
            case point
            /// Light scattered around something bright, out to `radius`. `inner` is the radius of the bright disc.
            case glare
            /// Marks the selection.
            case ring
        }

        public var kind: Kind
        public var centre: CGPoint
        public var radius: Double
        /// Linear RGB.
        public var colour: SIMD3<Float>
        public var strength: Double, inner: Double

        public init(kind: Kind, centre: CGPoint, radius: Double = 0, colour: SIMD3<Float>, strength: Double = 1, inner: Double = 0) {
            self.kind = kind
            self.centre = centre
            self.radius = radius
            self.colour = colour
            self.strength = strength
            self.inner = inner
        }
    }

    /// The outline of a galaxy, nebula or star cluster.
    public struct Mark: Sendable, Equatable {
        public enum Style: Int, Sendable { case outline, dashed, crossed, ticked }

        public var style: Style
        public var centre: CGPoint
        /// Half the length of each axis, in points.
        public var semiMajor: Double
        public var semiMinor: Double
        /// From the right-hand side of the screen to the major axis, anticlockwise, in radians.
        public var angle: Double
        /// Linear RGB.
        public var colour: SIMD3<Float>
        public var opacity: Float

        public init(style: Style, centre: CGPoint, semiMajor: Double, semiMinor: Double, angle: Double, colour: SIMD3<Float>, opacity: Float = 1) {
            self.style = style
            self.centre = centre
            self.semiMajor = semiMajor
            self.semiMinor = semiMinor
            self.angle = angle
            self.colour = colour
            self.opacity = opacity
        }
    }

    /// A telescope picture stretched over its place on the sky.
    public struct Picture: Sendable, Equatable {
        /// The name of its file.
        public var name: String
        /// Which of the grids given to the renderer it uses.
        public var grid: Int
        /// The longer side on screen, in points. Decides how sharp a version is loaded.
        public var length: Double
        public var opacity: Float

        public init(name: String, grid: Int, length: Double, opacity: Float) {
            self.name = name
            self.grid = grid
            self.length = length
            self.opacity = opacity
        }
    }

    /// The drawing of a constellation.
    public struct Artwork: Sendable, Equatable {
        /// Which of the drawings, and of the grids given to the renderer.
        public var index: Int
        public var strength: Float
        public init(index: Int, strength: Float) {
            self.index = index
            self.strength = strength
        }
    }

    /// Squares along each side of a picture's grid. Enough to follow the projection and refraction closely.
    public static let pictureSquares = 16

    public struct Label: Sendable, Equatable {
        public enum Placement: Sendable {
            case centred, rightOf(gap: Double)
            /// Centred, or a little lower or higher if another label is in the way.
            case near
        }

        public var text: String
        public var anchor: CGPoint
        public var placement: Placement
        public var size: Double
        public var colour: SIMD4<Float>
        /// Extra space between letters, as a share of the size.
        public var spacing = 0.0
        public var isBold = false

        public init(_ text: String, at anchor: CGPoint, placement: Placement, size: Double, colour: SIMD4<Float>, spacing: Double = 0, isBold: Bool = false) {
            self.text = text
            self.anchor = anchor
            self.placement = placement
            self.size = size
            self.colour = colour
            self.spacing = spacing
            self.isBold = isBold
        }

        public static func == (a: Self, b: Self) -> Bool { a.text == b.text && a.anchor == b.anchor }
    }

    public var camera: SkyCamera
    /// From ICRS axes to the camera's frame.
    public var fromICRS: simd_double3x3
    /// From the camera's frame to the equator of date.
    public var toEquatorial: simd_double3x3
    /// Whether the frame is the horizon, so refraction applies.
    public var isHorizontal: Bool
    public var showsGround: Bool
    /// The faintest star an eye sees without any air in the way. With `air`, the sky's brightness decides instead.
    public var faintestMagnitude: Double
    /// Magnitudes gained by zooming in.
    public var gain = 0.0
    /// No star fainter than this can show anywhere in the picture.
    public var faintestAnywhere: Double
    public var air: Air?
    /// Light on the ground, times the exposure, as it leaves a white surface.
    public var groundLight = SIMD3(0.05, 0.055, 0.06)
    /// Plain ground without one.
    public var landscape: Landscape?
    /// Multiplies the map of the Milky Way.
    public var milkyWay = 0.0
    /// Strength of the twinkling, and seconds for its movement.
    public var twinkling = 0.0
    public var seconds = 0.0
    /// Everything in shades of red.
    public var isRed = false
    /// 0 to 1.
    public var figureOpacity: Float = 0, borderOpacity: Float = 0
    /// Drawn in order, behind everything else.
    public var pictures: [Picture] = []
    public var artwork: [Artwork] = []
    public var marks: [Mark] = []
    /// Cells of the large catalogue that are in view.
    public var deepStars: [Int] = []
    /// The observer's velocity in units of the speed of light, on ICRS axes.
    public var observerVelocity = SIMD3<Double>.zero
    /// Degrees between lines, or nil for no grid.
    public var frameGridStep: Double?
    public var equatorialGridStep: Double?
    public var showsHorizonLine = false
    /// Kilometres. Needed for the edge of shadows.
    public var solarRadius = 695_700.0
    /// Furthest first.
    public var globes: [Globe] = []
    /// Drawn in order.
    public var sprites: [Sprite]
    /// Most important first. Labels that would overlap an earlier one are left out.
    public var labels: [Label]

    public init(camera: SkyCamera, fromICRS: simd_double3x3, toEquatorial: simd_double3x3, isHorizontal: Bool, showsGround: Bool,
                faintestMagnitude: Double, frameGridStep: Double? = nil, equatorialGridStep: Double? = nil,
                sprites: [Sprite] = [], labels: [Label] = []) {
        self.camera = camera
        self.fromICRS = fromICRS
        self.toEquatorial = toEquatorial
        self.isHorizontal = isHorizontal
        self.showsGround = showsGround
        self.faintestMagnitude = faintestMagnitude
        faintestAnywhere = faintestMagnitude
        self.frameGridStep = frameGridStep
        self.equatorialGridStep = equatorialGridStep
        self.sprites = sprites
        self.labels = labels
    }
}
