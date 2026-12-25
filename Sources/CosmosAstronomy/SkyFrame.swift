import CosmosCore
import simd

/// Rotations that turn directions on ICRS axes into the sky as seen at one instant and place.
///
/// Directions must already include light deflection and aberration (`BodyPosition.direction`,
/// `AstronomyEngine.directions(of:at:from:)`). What remains is a pure rotation, so a GPU can apply it to every star.
public struct SkyFrame: Sendable {
    /// To the true equator and equinox of date: x at RA 0h, y at RA 6h, z at the north celestial pole.
    public let toEquatorial: simd_double3x3
    /// To the horizon: x north, y west, z up. Without refraction. Nil when no location is set.
    public let toHorizontal: simd_double3x3?
}

/// Everything in the solar system at one instant, with the rotations to draw it.
public struct SkySnapshot: Sendable {
    public let frame: SkyFrame
    public let bodies: [BodyPosition]
    /// In units of the speed of light, relative to the solar system, on ICRS axes. Shifts all stars by up to 21 arcseconds.
    public let observerVelocity: SIMD3<Double>
}

extension HorizontalCoordinates {
    /// From a direction with x north, y west, z up.
    public init(direction: SIMD3<Double>) {
        let azimuth = atan2(-direction.y, direction.x) * 180 / .pi
        self.init(azimuth: azimuth < 0 ? azimuth + 360 : azimuth,
                  altitude: atan2(direction.z, (direction.x * direction.x + direction.y * direction.y).squareRoot()) * 180 / .pi)
    }
}
