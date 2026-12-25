import Foundation
import simd

/// One square of the sky in the HEALPix division that sky surveys are published in (Górski et al. 2005, nested numbering). Order 0 divides
/// the sky into 12 equal areas; every further order divides each of them into four.
public struct SkyTile: Hashable, Sendable {
    public let order: Int, index: Int

    public init(order: Int, index: Int) {
        self.order = order
        self.index = index
    }

    /// Pixels along each side of a tile's image.
    public static let pixels = 512
    public static func count(order: Int) -> Int { 12 << (2 * order) }
    public static let whole = (0..<12).map { SkyTile(order: 0, index: $0) }

    /// Radians along the side of an image's pixel, on average over the sky.
    public static func pixelAngle(order: Int) -> Double { (4 * Double.pi / Double(count(order: order))).squareRoot() / Double(pixels) }

    public var parts: [SkyTile] { (0..<4).map { SkyTile(order: order + 1, index: index * 4 + $0) } }

    /// The larger tile that contains this one.
    public func ancestor(order: Int) -> SkyTile { SkyTile(order: order, index: index >> (2 * (self.order - order))) }

    /// Where this tile lies in the image of a larger one that contains it: the upper left corner and the side, as shares of that image.
    public func place(in ancestor: SkyTile) -> (left: Double, top: Double, side: Double) {
        let levels = order - ancestor.order, side = 1 / Double(1 << levels), (x, y) = Self.position(index & ((1 << (2 * levels)) - 1))
        return (Double(y) * side, Double(x) * side, side)
    }

    /// Unit vector on ICRS axes. `u` runs from 0 at the left edge of the image to 1 at the right, `v` from 0 at the top to 1 at the bottom.
    public func direction(u: Double, v: Double) -> SIMD3<Double> {
        let (x, y) = Self.position(index & (Self.count(order: order) / 12 - 1)), side = Double(1 << order)
        return Self.direction(face: index >> (2 * order), x: (Double(x) + v) / side, y: (Double(y) + u) / side)
    }

    public var centre: SIMD3<Double> { direction(u: 0.5, v: 0.5) }

    /// Even bits give the place along the first side, odd bits along the second.
    private static func position(_ index: Int) -> (x: Int, y: Int) {
        var x = 0, y = 0, bit = 0
        while index >> (2 * bit) != 0 {
            x |= (index >> (2 * bit) & 1) << bit
            y |= (index >> (2 * bit + 1) & 1) << bit
            bit += 1
        }
        return (x, y)
    }

    /// `x` and `y` from 0 to 1 across one of the 12 largest tiles: to the north-east and to the north-west from its southern corner.
    private static func direction(face: Int, x: Double, y: Double) -> SIMD3<Double> {
        let ring = Double(face / 4 + 2) - x - y // 0 at the north pole, 4 at the south pole
        let column = Double([1, 3, 5, 7, 0, 2, 4, 6, 1, 3, 5, 7][face])
        let nearest = min(1, ring, 4 - ring), t = nearest * nearest / 3
        let z = ring < 1 ? 1 - t : ring > 3 ? t - 1 : (2 - ring) * 2 / 3
        // Close to the poles 1 - z² would lose digits.
        let across = ring < 1 || ring > 3 ? (t * (2 - t)).squareRoot() : (1 - z * z).squareRoot()
        let longitude = nearest < 1e-15 ? 0 : .pi / 4 * (column * nearest + x - y) / nearest
        return SIMD3(across * cos(longitude), across * sin(longitude), z)
    }
}
