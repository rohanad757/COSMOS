@testable import CosmosAstronomy
import Foundation
import simd
import Testing

private let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let kernel = Result { try SPKKernel(contentsOf: root.appending(path: "Resources/Ephemeris/de440s.bsp")) }
private let engine = Result {
    AstronomyEngine(kernel: try kernel.get(), earthOrientation: try EarthOrientationTable(contentsOf: root.appending(path: "Resources/EarthOrientation/finals2000A.all")))
}
private let date = Date(timeIntervalSince1970: 1_798_149_600) // 2026-12-24 22:00 UTC

@Suite struct SolarSystemStateTests {
    private func rows(_ kind: String) throws -> [[String]] {
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/solar-system-3d.csv")
        return try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map { $0.split(separator: ",").map(String.init) }.filter { $0[0] == kind }
    }

    @Test func positionsMatchHorizons() throws {
        let rows = try rows("position")
        #expect(rows.count == 60)
        var worst = 0.0
        for row in rows {
            let body = try #require(SolarSystemBody(rawValue: row[1])), v = try row[2...].map { try #require(Double($0)) }
            let seconds = (v[0] - 2_451_545) * 86_400
            let sun = try kernel.get().state(of: 10, at: seconds), state = try kernel.get().state(of: body.naifID, at: seconds)
            worst = max(worst, simd_distance(state.position - sun.position, SIMD3(v[1], v[2], v[3])))
            #expect(simd_distance(state.velocity - sun.velocity, SIMD3(v[4], v[5], v[6])) < 1e-5)
        }
        print("VECTORS worst \(worst) km")
        #expect(worst < 5)
    }

    /// The point of each body that faces the observer, and its pole. This checks tilt, rotation and direction of rotation.
    @Test func rotationsMatchHorizons() throws {
        let rows = try rows("rotation"), engine = try engine.get()
        #expect(rows.count == 66)
        var worst: [SolarSystemBody: (point: Double, pole: Double)] = [:]
        for row in rows {
            let body = try #require(SolarSystemBody(rawValue: row[1])), v = try row[3...].map { try #require(Double($0)) }
            let date = try Date(row[2], strategy: .iso8601), time = engine.time(at: date), seconds = time.tdb.secondsSinceJ2000
            let observer = try engine.kernel.state(of: body == .sun ? 399 : 10, at: seconds).position
            var emitted = seconds
            for _ in 0..<3 { emitted = seconds - simd_distance(try engine.kernel.state(of: body.naifID, at: emitted).position, observer) / AstronomyEngine.speedOfLight }
            let earlier = engine.time(at: date.addingTimeInterval(emitted - seconds))
            let state = try #require(try engine.solarSystem(at: earlier).bodies.first { $0.body == body })
            let seen = state.toFixed * simd_normalize(observer - (try engine.kernel.state(of: body.naifID, at: emitted).position))
            // Planetodetic latitude: perpendicular to the flattened surface where the line of sight to the centre meets it.
            let ratio = body.radius / body.polarRadius
            let latitude = atan2(seen.z * ratio * ratio, hypot(seen.x, seen.y))
            // The IAU counts longitude eastwards on Earth, the Moon, the Sun, dwarf planets and planets that turn backwards,
            // and westwards on the other planets.
            let isEast = [.earth, .moon, .sun, .pluto].contains(body) || body.rotationPeriod < 0
            let longitude = atan2(seen.y, seen.x) * (isEast ? 1 : -1)
            func direction(_ l: Double, _ b: Double) -> SIMD3<Double> { SIMD3(cos(b) * cos(l), cos(b) * sin(l), sin(b)) }
            func angle(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { 2 * asin(simd_distance(a, b) / 2) * 180 / .pi }
            let point = angle(direction(longitude, latitude), direction(v[0] * .pi / 180, v[1] * .pi / 180))
            let pole = angle(state.toFixed.transpose * SIMD3(0, 0, 1), direction(v[2] * .pi / 180, v[3] * .pi / 180))
            let old = worst[body] ?? (0, 0)
            worst[body] = (max(old.point, point), max(old.pole, pole))
        }
        for body in SolarSystemBody.allCases { print("ROTATION \(body.name) \(worst[body]!)") }
        for (body, error) in worst { #expect(error.point < 0.05 && error.pole < 0.02, "\(body.name) \(error)") }
    }

    @Test func axialTiltsAreTheKnownOnes() throws {
        let state = try engine.get().solarSystem(at: engine.get().time(at: date))
        for (body, tilt) in [(SolarSystemBody.earth, 23.44), (.mars, 25.19), (.jupiter, 3.13), (.saturn, 26.73), (.uranus, 97.77), (.venus, 177.36), (.pluto, 119.6)] {
            #expect(abs(try #require(state.axialTilt(of: body)) - tilt) < 0.4, "\(body.name)")
        }
        #expect(state.axialTilt(of: .sun) == nil)
        #expect(abs(state.speed(of: .earth)! - 30.27) < 0.05)
        #expect((0.96...1.11).contains(state.speed(of: .moon)!)) // fastest when closest to Earth, as on this date
    }

    @Test(arguments: SolarSystemBody.allCases.filter { $0 != .sun })
    func orbitsRunThroughTheBodyAndAlmostClose(body: SolarSystemBody) throws {
        let engine = try engine.get()
        for date in [date, Date(timeIntervalSince1970: -3_786_825_600), Date(timeIntervalSince1970: 5_680_281_600)] {
            let time = engine.time(at: date), state = try engine.solarSystem(at: time)
            let path = try #require(try engine.orbit(of: body, around: time)), points = path.points(through: state, at: time)
            let here = state[body].position - state[try #require(body.parent)].position
            #expect(path.covers(time) && points.count == 723)
            #expect(points.first { $0.age == 0 }?.point == here)
            // No jump where the present position is inserted, and one orbit later it is back where it was.
            let steps = zip(points, points.dropFirst()).map { simd_distance($0.point, $1.point) }
            #expect(steps.max()! < simd_length(here) * 0.02)
            #expect(simd_distance(path.points.first!, path.points.last!) < simd_length(here) * (body == .moon ? 0.15 : 0.04), "\(body.name)")
        }
        #expect(try engine.orbit(of: .sun, around: engine.time(at: date)) == nil)
    }
}
