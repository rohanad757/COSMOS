import CoreGraphics
import simd

/// One picture of the sky. Positions are in points from the top left.
public struct SkyScene: Sendable {
    public struct Sprite: Sendable, Equatable {
        public enum Kind: Int, Sendable { case point, sun, lit, ring }

        public var kind: Kind
        public var centre: CGPoint
        public var radius: Double
        /// Linear RGB.
        public var colour: SIMD3<Float>
        /// For `lit`: where the light comes from. x right, y up, z towards the viewer.
        public var light: SIMD3<Float>

        public init(kind: Kind, centre: CGPoint, radius: Double, colour: SIMD3<Float>, light: SIMD3<Float> = SIMD3(0, 0, 1)) {
            self.kind = kind
            self.centre = centre
            self.radius = radius
            self.colour = colour
            self.light = light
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

        public init(style: Style, centre: CGPoint, semiMajor: Double, semiMinor: Double, angle: Double, colour: SIMD3<Float>) {
            self.style = style
            self.centre = centre
            self.semiMajor = semiMajor
            self.semiMinor = semiMinor
            self.angle = angle
            self.colour = colour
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

        public init(_ text: String, at anchor: CGPoint, placement: Placement, size: Double, colour: SIMD4<Float>) {
            self.text = text
            self.anchor = anchor
            self.placement = placement
            self.size = size
            self.colour = colour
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
    public var faintestMagnitude: Double
    public var showsFigures = false
    public var showsBorders = false
    /// Drawn in order, behind everything else.
    public var pictures: [Picture] = []
    public var marks: [Mark] = []
    /// Degrees between lines, or nil for no grid.
    public var frameGridStep: Double?
    public var equatorialGridStep: Double?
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
        self.frameGridStep = frameGridStep
        self.equatorialGridStep = equatorialGridStep
        self.sprites = sprites
        self.labels = labels
    }
}
