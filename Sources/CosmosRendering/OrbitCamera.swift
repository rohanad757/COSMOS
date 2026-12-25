import CoreGraphics
import simd

/// A camera that circles a centre at some distance, with an ordinary perspective picture.
///
/// Works on any right-handed axes with z up. All lengths are kilometres in Float64, so a planet 6 billion kilometres
/// away is still placed to a fraction of a metre.
public struct OrbitCamera: Equatable, Sendable {
    /// Degrees from the top to the bottom of the picture.
    public static let fieldOfView = 45.0
    /// Up to 200 astronomical units.
    public static let furthest = 3e10

    /// Degrees around the z axis.
    public private(set) var longitude: Double
    /// Degrees above the xy plane, -89 ... 89.
    public private(set) var latitude: Double
    public var distance: Double

    public init(longitude: Double, latitude: Double, distance: Double) {
        self.longitude = longitude
        self.latitude = latitude
        self.distance = distance
        look(longitude: longitude, latitude: latitude)
    }

    public mutating func look(longitude: Double, latitude: Double) {
        self.longitude = longitude.remainder(dividingBy: 360)
        self.latitude = min(89, max(-89, latitude))
    }

    /// From the centre to the camera.
    public var offset: SIMD3<Double> { SkyCamera.direction(longitude: longitude, latitude: latitude) * distance }

    /// Rows: right, up and forward.
    public var toView: simd_double3x3 {
        let (l, b) = (longitude * .pi / 180, latitude * .pi / 180)
        let forward = -SkyCamera.direction(longitude: longitude, latitude: latitude)
        return simd_double3x3(rows: [SIMD3(-sin(l), cos(l), 0), SIMD3(-sin(b) * cos(l), -sin(b) * sin(l), cos(b)), forward])
    }

    /// Points per unit of slope: something as large as it is far away covers this many points.
    public static func focalLength(in size: CGSize) -> Double { size.height / 2 / tan(fieldOfView * .pi / 360) }

    /// `view` is relative to the camera, on its own axes. Nil when it is behind the camera.
    public static func project(_ view: SIMD3<Double>, in size: CGSize) -> CGPoint? {
        guard view.z > 0 else { return nil }
        let scale = focalLength(in: size) / view.z
        return CGPoint(x: size.width / 2 + view.x * scale, y: size.height / 2 - view.y * scale)
    }

    /// The smallest upright rectangle around a ball, in points, or nil when it is out of sight.
    /// Exact also near the edge of the picture, where perspective stretches a ball into an ellipse.
    public static func bounds(ofBallAt view: SIMD3<Double>, radius: Double, in size: CGSize) -> CGRect? {
        let focal = focalLength(in: size), limit = 89 * Double.pi / 180
        func range(_ across: Double, _ extent: Double) -> ClosedRange<Double>? {
            let distance = hypot(across, view.z)
            guard distance > radius * 1.0001 else { return -extent / 2 ... extent / 2 }
            let middle = atan2(across, view.z), half = asin(radius / distance)
            guard middle - half < limit, middle + half > -limit else { return nil }
            let low = tan(max(-limit, middle - half)) * focal, high = tan(min(limit, middle + half)) * focal
            guard low < extent / 2, high > -extent / 2 else { return nil }
            return max(low, -extent / 2) ... min(high, extent / 2)
        }
        guard let x = range(view.x, size.width), let y = range(view.y, size.height) else { return nil }
        return CGRect(x: size.width / 2 + x.lowerBound, y: size.height / 2 - y.upperBound,
                      width: x.upperBound - x.lowerBound, height: y.upperBound - y.lowerBound)
    }
}
