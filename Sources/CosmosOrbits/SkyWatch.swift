import CosmosAstronomy
import CosmosCore
import Foundation
import simd

/// Where one satellite stands in the sky of one place at one moment.
public struct SatelliteSighting: Sendable, Equatable {
    /// Unit vector to it on the axes of the horizon: x north, y west, z up. Without refraction.
    public var direction: SIMD3<Double>
    /// Kilometres from the observer, and above the ground.
    public var distance: Double, height: Double
    public var sunlight: Sunlight

    public var altitude: Double { HorizontalCoordinates(direction: direction).altitude }
}

/// One moment over one place. Earth's rotation and the Sun are worked out once and shared by all satellites.
public struct SkyWatch: Sendable {
    public let date: Date
    private let station: GroundStation
    private let fromTEME: simd_double3x3
    /// Kilometres on axes that turn with Earth.
    private let sun: SIMD3<Double>

    public init(engine: AstronomyEngine, station: GroundStation, date: Date) throws {
        let frame = try engine.earthFrame(at: engine.time(at: date))
        self.date = date
        self.station = station
        fromTEME = frame.fromTEME
        sun = frame.sun
    }

    /// Nil once the orbit makes no sense any more, for example because the satellite has fallen.
    public func sighting(of satellite: SGP4) -> SatelliteSighting? {
        guard let state = try? satellite.state(at: date) else { return nil }
        let fixed = fromTEME * state.position, relative = fixed - station.position, distance = simd_length(relative)
        return SatelliteSighting(direction: station.toHorizon * (relative / distance), distance: distance, height: GroundPoint(below: fixed).altitude,
                                 sunlight: Sunlight(at: fixed, sun: sun))
    }

    /// The way of a satellite across the sky around this moment, in even steps, as long as it stays above the horizon and at most `limit` seconds
    /// to either side. Empty if it is not up.
    public func track(of satellite: SGP4, engine: AstronomyEngine, step: Double, limit: Double) -> [(date: Date, sighting: SatelliteSighting)] {
        func walk(_ step: Double) -> [(Date, SatelliteSighting)] {
            var result: [(Date, SatelliteSighting)] = []
            // The Sun hardly moves in so short a time, so the shared one is good enough for the shadow.
            for index in 1...max(1, Int(limit / abs(step))) {
                let moment = date + Double(index) * step
                guard let state = try? satellite.state(at: moment) else { break }
                let fixed = AstronomyEngine.fromTEME(at: engine.time(at: moment)) * state.position, relative = fixed - station.position, distance = simd_length(relative)
                let direction = station.toHorizon * (relative / distance)
                guard direction.z > 0 else { break }
                result.append((moment, SatelliteSighting(direction: direction, distance: distance, height: GroundPoint(below: fixed).altitude, sunlight: Sunlight(at: fixed, sun: sunTurned(by: moment.timeIntervalSince(date))))))
            }
            return result
        }
        guard let now = sighting(of: satellite), now.direction.z > 0 else { return [] }
        return walk(-step).reversed() + [(date, now)] + walk(step)
    }

    /// The Sun on axes that turn with Earth, some seconds later.
    private func sunTurned(by seconds: Double) -> SIMD3<Double> {
        let angle = -seconds * 2 * .pi / 86_400
        return SIMD3(sun.x * cos(angle) - sun.y * sin(angle), sun.x * sin(angle) + sun.y * cos(angle), sun.z)
    }
}
