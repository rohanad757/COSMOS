import CoreGraphics
import simd

/// Where the map looks, and the stereographic projection that puts directions on screen.
///
/// Works in any right-handed frame seen from inside, where longitude grows to the left: right ascension, or azimuth
/// counted westwards.
public struct SkyCamera: Equatable, Sendable {
    public static let fieldOfViewRange = 0.1...130.0

    /// Degrees, 0 ..< 360.
    public private(set) var longitude: Double
    /// Degrees, -90 ... 90.
    public private(set) var latitude: Double
    /// Degrees from the top to the bottom of the picture.
    public private(set) var fieldOfView: Double

    public init(longitude: Double, latitude: Double, fieldOfView: Double) {
        self.longitude = longitude
        self.latitude = latitude
        self.fieldOfView = fieldOfView
        look(longitude: longitude, latitude: latitude)
        setFieldOfView(fieldOfView)
    }

    public var direction: SIMD3<Double> { Self.direction(longitude: longitude, latitude: latitude) }

    public mutating func look(longitude: Double, latitude: Double) {
        let turned = longitude.truncatingRemainder(dividingBy: 360)
        self.longitude = turned < 0 ? turned + 360 : turned
        self.latitude = min(90, max(-90, latitude))
    }

    public mutating func look(at direction: SIMD3<Double>) {
        let (longitude, latitude) = Self.angles(direction)
        look(longitude: longitude, latitude: latitude)
    }

    public mutating func setFieldOfView(_ degrees: Double) {
        fieldOfView = min(Self.fieldOfViewRange.upperBound, max(Self.fieldOfViewRange.lowerBound, degrees))
    }

    /// Turns so that what was under `start` ends up under `end`.
    public mutating func drag(from start: CGPoint, to end: CGPoint, in size: CGSize) {
        let a = Self.angles(direction(at: start, in: size)), b = Self.angles(direction(at: end, in: size))
        // Close to the zenith a small movement can swing the longitude right round, so limit it.
        let turn = (a.longitude - b.longitude).remainder(dividingBy: 360)
        look(longitude: longitude + min(20, max(-20, turn)), latitude: latitude + a.latitude - b.latitude)
    }

    /// Changes the field of view and keeps what is under `point` in place.
    public mutating func zoom(by factor: Double, around point: CGPoint, in size: CGSize) {
        var zoomed = self
        zoomed.setFieldOfView(fieldOfView / factor)
        let before = Self.angles(direction(at: point, in: size)), after = Self.angles(zoomed.direction(at: point, in: size))
        let turn = (before.longitude - after.longitude).remainder(dividingBy: 360)
        zoomed.look(longitude: longitude + min(20, max(-20, turn)), latitude: latitude + before.latitude - after.latitude)
        self = zoomed
    }

    /// Rows: right, up and forward.
    var toView: simd_double3x3 {
        let (l, b) = (longitude * .pi / 180, latitude * .pi / 180)
        return simd_double3x3(rows: [SIMD3(sin(l), -cos(l), 0), SIMD3(-sin(b) * cos(l), -sin(b) * sin(l), cos(b)), direction])
    }

    /// Points per radian in the middle of the picture.
    public func focalLength(in size: CGSize) -> Double { size.height / 4 / tan(fieldOfView * .pi / 720) }

    /// The position in points from the top left, or nil when it is behind the viewer.
    public func project(_ direction: SIMD3<Double>, in size: CGSize) -> CGPoint? {
        let view = toView * direction
        guard view.z > -0.8 else { return nil }
        let scale = 2 * focalLength(in: size) / (1 + view.z)
        return CGPoint(x: size.width / 2 + view.x * scale, y: size.height / 2 - view.y * scale)
    }

    public func direction(at point: CGPoint, in size: CGSize) -> SIMD3<Double> {
        let scale = 2 * focalLength(in: size)
        let x = (point.x - size.width / 2) / scale, y = (size.height / 2 - point.y) / scale, r = x * x + y * y
        return toView.transpose * (SIMD3(2 * x, 2 * y, 1 - r) / (1 + r))
    }

    /// The angle from the middle of the picture to its corner, in radians.
    public func cornerAngle(in size: CGSize) -> Double {
        2 * atan((size.width * size.width + size.height * size.height).squareRoot() / 2 / (2 * focalLength(in: size)))
    }

    public static func direction(longitude: Double, latitude: Double) -> SIMD3<Double> {
        let (l, b) = (longitude * .pi / 180, latitude * .pi / 180)
        return SIMD3(cos(b) * cos(l), cos(b) * sin(l), sin(b))
    }

    /// Degrees.
    public static func angles(_ direction: SIMD3<Double>) -> (longitude: Double, latitude: Double) {
        (atan2(direction.y, direction.x) * 180 / .pi,
         atan2(direction.z, (direction.x * direction.x + direction.y * direction.y).squareRoot()) * 180 / .pi)
    }
}
