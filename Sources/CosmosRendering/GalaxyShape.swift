import simd

/// A galaxy as the GPU needs it: a map of its disc seen from above, and how thick each part is. Lengths in kiloparsecs.
public struct GalaxyShape: Sendable {
    /// Old stars, young stars and dust, row by row from (-radius, -radius) to (radius, radius).
    public let map: [SIMD4<Float>]
    public let side: Int
    public let radius: Double
    public let heights: SIMD3<Double>
    public let bulge: (scale: SIMD3<Double>, angle: Double, brightness: Double)

    public init(map: [SIMD4<Float>], side: Int, radius: Double, heights: SIMD3<Double>, bulge: (scale: SIMD3<Double>, angle: Double, brightness: Double)) {
        precondition(map.count == side * side)
        self.map = map
        self.side = side
        self.radius = radius
        self.heights = heights
        self.bulge = bulge
    }
}
