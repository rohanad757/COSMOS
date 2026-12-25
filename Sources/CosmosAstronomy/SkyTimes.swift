import CosmosCore
import Foundation
import simd

/// Something whose height above the horizon can be followed through a day.
public enum SkyTarget: Hashable, Sendable {
    case body(SolarSystemBody)
    /// A unit vector on ICRS axes, as seen from Earth.
    case fixed(SIMD3<Double>)

    /// Degrees of the centre, without refraction, at which the upper edge appears on a level horizon: 34 arcminutes of refraction,
    /// and 16 for the radius of the Sun and Moon. The usual convention of almanacs.
    public var horizonAltitude: Double {
        switch self {
        case .body(.sun), .body(.moon): -50.0 / 60
        default: -34.0 / 60
        }
    }
}

/// How high something stands over a stretch of time.
public struct SkyTrack: Sendable {
    public struct Point: Sendable, Equatable {
        public let date: Date
        /// Degrees, without refraction.
        public let altitude: Double
    }
    public let target: SkyTarget
    public let points: [Point]
    /// When the upper edge crosses a level horizon.
    public let rises: [Date], sets: [Date]
    /// When it is highest.
    public let highest: Point
}

extension AstronomyEngine {
    /// The rotations of the sky at one instant.
    public func frame(at time: AstronomicalTime, from location: GeographicLocation?) throws -> SkyFrame { try snapshotFrame(at: time, from: location) }

    /// Degrees above the horizon, without refraction.
    public func altitude(of target: SkyTarget, at date: Date, from location: GeographicLocation) throws -> Double {
        let time = time(at: date)
        switch target {
        case .body(let body):
            guard let altitude = try positions(of: [body], at: time, from: location).first?.horizontal?.altitude else { throw EphemerisError.outsideCoverage }
            return altitude
        case .fixed(let direction):
            guard let toHorizontal = try frame(at: time, from: location).toHorizontal else { throw EphemerisError.outsideCoverage }
            return asin(min(1, max(-1, (toHorizontal * direction).z))) * 180 / .pi
        }
    }

    /// Follows `target` through `interval`. Rising and setting are exact to about a second for the calculated sky; real ones differ by
    /// a minute or more with the weather, and with hills and the height of the observer.
    public func track(of target: SkyTarget, during interval: DateInterval, from location: GeographicLocation, samples: Int = 97) throws -> SkyTrack {
        let points = try (0..<samples).map { index -> SkyTrack.Point in
            let date = interval.start.addingTimeInterval(interval.duration * Double(index) / Double(samples - 1))
            return .init(date: date, altitude: try altitude(of: target, at: date, from: location))
        }
        var rises: [Date] = [], sets: [Date] = []
        for (date, isRising) in try crossings(of: target.horizonAltitude, points: points, target: target, from: location) {
            if isRising { rises.append(date) } else { sets.append(date) }
        }
        // A parabola through the highest sample and its neighbours.
        let top = points.indices.max { points[$0].altitude < points[$1].altitude }!
        var highest = points[top]
        if top > 0, top < samples - 1 {
            let (a, b, c) = (points[top - 1].altitude, points[top].altitude, points[top + 1].altitude), bend = a - 2 * b + c
            if bend < 0 {
                let step = interval.duration / Double(samples - 1), date = points[top].date.addingTimeInterval((a - c) / (2 * bend) * step)
                highest = .init(date: date, altitude: try altitude(of: target, at: date, from: location))
            }
        }
        return SkyTrack(target: target, points: points, rises: rises, sets: sets, highest: highest)
    }

    /// When the target passes an altitude, and whether it is rising then.
    public func crossings(of altitude: Double, points: [SkyTrack.Point], target: SkyTarget, from location: GeographicLocation) throws -> [(date: Date, isRising: Bool)] {
        try zip(points, points.dropFirst()).compactMap { before, after in
            guard (before.altitude < altitude) != (after.altitude < altitude) else { return nil }
            var low = before, high = after
            for _ in 0..<30 where high.date.timeIntervalSince(low.date) > 0.5 {
                let date = low.date.addingTimeInterval(high.date.timeIntervalSince(low.date) / 2)
                let middle = SkyTrack.Point(date: date, altitude: try self.altitude(of: target, at: date, from: location))
                if (middle.altitude < altitude) == (before.altitude < altitude) { low = middle } else { high = middle }
            }
            return (low.date, after.altitude > before.altitude)
        }
    }

    /// The share of sunlight that reaches the middle of the Moon past Earth. Below 1 only during a lunar eclipse. Light bent into
    /// the shadow by Earth's air is not counted.
    public func sunlightOnMoon(_ moon: BodyPosition, fromMoonToEarth earth: SIMD3<Double>) -> Double {
        let away = simd_length(earth), separation = acos(min(1, max(-1, simd_dot(earth / away, moon.toSun))))
        return SkyConditions.uncovered(separation: separation * 180 / .pi, disc: asin(SolarSystemBody.sun.radius / moon.sunDistance) * 180 / .pi,
                                       cover: asin(SolarSystemBody.earth.radius / away) * 180 / .pi)
    }

    /// How a body is turned towards the observer: at the moment its light left, not now. Jupiter turns 25° while its light travels.
    public func appearance(of position: BodyPosition, at time: AstronomicalTime) throws -> (toFixed: simd_double3x3, fromMoonToEarth: SIMD3<Double>) {
        let emitted = Epoch<TDB>(day: time.tdb.day, fraction: time.tdb.fraction - position.lightTime / 86_400)
        let toFixed = position.body.rotation?.toFixed(at: emitted) ?? matrix_identity_double3x3
        guard position.body == .moon else { return (toFixed, .zero) }
        let seconds = emitted.secondsSinceJ2000
        return (toFixed, try kernel.state(of: SolarSystemBody.earth.naifID, at: seconds).position - kernel.state(of: SolarSystemBody.moon.naifID, at: seconds).position)
    }
}
