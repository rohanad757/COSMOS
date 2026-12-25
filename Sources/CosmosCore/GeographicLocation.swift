/// A place on Earth: WGS 84 degrees, north and east positive, and metres above the ellipsoid.
public struct GeographicLocation: Equatable, Sendable {
    public let latitude: Double
    public let longitude: Double
    public let elevation: Double

    /// Returns nil if any value is outside its physical range or not a number.
    public init?(latitude: Double, longitude: Double, elevation: Double = 0) {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude), (-500...9_000).contains(elevation) else {
            return nil
        }
        self.latitude = latitude
        self.longitude = longitude
        self.elevation = elevation
    }
}
