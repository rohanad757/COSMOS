import CERFA
import CosmosAstronomy
import CosmosCore
import Foundation
import simd

/// A place on Earth from which the sky is watched.
public struct GroundStation: Sendable, Equatable {
    /// Kilometres on axes that turn with Earth.
    public let position: SIMD3<Double>
    /// From those axes to the local ones: x north, y west, z up.
    public let toHorizon: simd_double3x3

    public init(_ place: GeographicLocation) {
        let longitude = place.longitude * .pi / 180, latitude = place.latitude * .pi / 180
        var metres = [0.0, 0, 0]
        _ = eraGd2gc(1, longitude, latitude, place.elevation, &metres) // 1: WGS 84
        position = SIMD3(metres[0], metres[1], metres[2]) / 1_000
        toHorizon = simd_double3x3(rows: [SIMD3(-sin(latitude) * cos(longitude), -sin(latitude) * sin(longitude), cos(latitude)),
                                          SIMD3(sin(longitude), -cos(longitude), 0),
                                          SIMD3(cos(latitude) * cos(longitude), cos(latitude) * sin(longitude), sin(latitude))])
    }

    /// Where something is in the sky and how far away, in kilometres. Without refraction.
    public func look(at fixed: SIMD3<Double>) -> (direction: HorizontalCoordinates, distance: Double) {
        let relative = fixed - position
        return (HorizontalCoordinates(direction: toHorizon * relative), simd_length(relative))
    }

    func sineOfAltitude(of fixed: SIMD3<Double>) -> Double {
        let relative = fixed - position
        return simd_dot(relative, SIMD3(toHorizon[0].z, toHorizon[1].z, toHorizon[2].z)) / simd_length(relative)
    }
}

/// The point on the ground below a satellite.
public struct GroundPoint: Equatable, Sendable {
    /// Degrees; east and north are positive.
    public var longitude: Double, latitude: Double
    /// Kilometres above sea level.
    public var altitude: Double

    public init(longitude: Double, latitude: Double, altitude: Double = 0) {
        self.longitude = longitude
        self.latitude = latitude
        self.altitude = altitude
    }

    public init(below fixed: SIMD3<Double>) {
        var metres = [fixed.x * 1_000, fixed.y * 1_000, fixed.z * 1_000], longitude = 0.0, latitude = 0.0, height = 0.0
        _ = eraGc2gd(1, &metres, &longitude, &latitude, &height)
        self.longitude = longitude * 180 / .pi
        self.latitude = latitude * 180 / .pi
        altitude = height / 1_000
    }
}

public enum Sunlight: Sendable, Equatable {
    case full, partial, none

    static let earthRadius = 6_378.137, sunRadius = 695_700.0

    /// Whether the Sun shines on something. Earth counts as a ball, and the glow of its air is left out, which shifts the
    /// moment of a low satellite's fading by a few seconds.
    public init(at position: SIMD3<Double>, sun: SIMD3<Double>) {
        let toSun = sun - position, far = simd_length(toSun), near = simd_length(position)
        let apart = acos(min(1, max(-1, simd_dot(-position / near, toSun / far))))
        let earth = asin(min(1, Self.earthRadius / near)), disc = asin(Self.sunRadius / far)
        self = apart >= earth + disc ? .full : apart <= earth - disc ? .none : .partial
    }
}
