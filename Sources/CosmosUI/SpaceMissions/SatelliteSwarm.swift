import CosmosOrbits
import CosmosRendering
import Dispatch
import Foundation
import simd

/// The satellites of the tracker and where they are. Thousands are worked out at once on all processor cores.
@MainActor final class SatelliteSwarm {
    /// Seconds for which the free fall from the last calculation is exact enough: 20 m in a low orbit.
    nonisolated static let reach = 10.0
    /// Seconds. Orbit data say nothing useful about moments further from their epoch.
    nonisolated static let oldest = 30 * 86_400.0

    private(set) var satellites: [SGP4] = []
    private(set) var indices: [Int: Int] = [:]
    private var emphasised: Set<Int> = []
    private var version = 0
    private var batch: (date: Date, states: [SIMD4<Float>])?
    /// How many are left out at the moment of the last calculation.
    private(set) var hidden = 0

    func set(_ satellites: [SGP4], emphasised: Set<Int>) {
        self.satellites = satellites
        self.emphasised = emphasised
        indices = Dictionary(satellites.enumerated().map { ($1.elements.catalogueNumber, $0) }, uniquingKeysWith: { first, _ in first })
        batch = nil
    }

    subscript(number: Int) -> SGP4? { indices[number].map { satellites[$0] } }

    /// Two values for each satellite, as `SolarSystemScene.Swarm` wants them.
    func states(at date: Date) -> (version: Int, states: [SIMD4<Float>], age: Double) {
        if let batch, abs(date.timeIntervalSince(batch.date)) <= Self.reach { return (version, batch.states, date.timeIntervalSince(batch.date)) }
        let satellites = satellites, emphasised = emphasised, count = satellites.count, chunk = 256
        let states = [SIMD4<Float>](unsafeUninitializedCapacity: count * 2) { buffer, filled in
            nonisolated(unsafe) let buffer = buffer
            DispatchQueue.concurrentPerform(iterations: (count + chunk - 1) / chunk) { part in
                for index in part * chunk..<min(count, (part + 1) * chunk) {
                    let elements = satellites[index].elements
                    var place = SIMD4<Float>(0, 0, 0, -1), velocity = SIMD4<Float>.zero
                    if abs(date.timeIntervalSince(elements.epoch)) < Self.oldest, let state = try? satellites[index].state(at: date) {
                        place = SIMD4(SIMD3<Float>(state.position), emphasised.contains(elements.catalogueNumber) ? 1 : 0)
                        velocity = SIMD4(SIMD3<Float>(state.velocity), 0)
                    }
                    (buffer.baseAddress! + index * 2).initialize(to: place)
                    (buffer.baseAddress! + index * 2 + 1).initialize(to: velocity)
                }
            }
            filled = count * 2
        }
        version += 1
        hidden = stride(from: 0, to: states.count, by: 2).count { states[$0].w < 0 }
        batch = (date, states)
        return (version, states, 0)
    }

    /// Kilometres on the satellites' axes, as the GPU works it out, or nil if hidden.
    static func place(_ index: Int, in states: [SIMD4<Float>], age: Double) -> SIMD3<Double>? {
        let start = states[index * 2]
        guard start.w >= 0 else { return nil }
        let r = SIMD3<Double>(Double(start.x), Double(start.y), Double(start.z)), v = states[index * 2 + 1], away = simd_length(r)
        return r + age * (SIMD3(Double(v.x), Double(v.y), Double(v.z)) - 0.5 * age * 398_600.4 / (away * away * away) * r)
    }
}
