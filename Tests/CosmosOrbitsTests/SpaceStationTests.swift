import CosmosAstronomy
import CosmosCore
import CosmosOrbits
import Foundation
import simd
import Testing

/// Compares with NASA's own trajectory of the Space Station, which JPL Horizons serves. It does not come from SGP4.
struct SpaceStationTests {
    static let engine: AstronomyEngine = {
        let resources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources").standardized
        return AstronomyEngine(kernel: try! SPKKernel(contentsOf: resources.appending(path: "Ephemeris/de440s.bsp")),
                               earthOrientation: try! EarthOrientationTable(contentsOf: resources.appending(path: "EarthOrientation/finals2000A.all")))
    }()
    static let greenwich = GeographicLocation(latitude: 51.4779, longitude: -0.0015, elevation: 47)!

    private func rows(_ kind: String) throws -> [[String]] {
        try fixture("iss-horizons.csv").split(separator: "\n").map { $0.split(separator: ",").map(String.init) }.filter { $0[0] == kind }
    }

    private func station() throws -> SGP4 {
        let line = try #require(try fixture("iss-horizons.csv").split(separator: "\n").first { $0.hasPrefix("E,") }).dropFirst(2)
        return try SGP4(ElementsFile.read(Data((ElementsFileTests.header + "\n" + line).utf8)).elements[0])
    }

    @Test func positionsAgreeWithNASA() throws {
        let station = try station()
        var worst = 0.0
        for row in try rows("V") {
            let v = row.compactMap(Double.init), date = Date(timeIntervalSince1970: (v[0] - 2_440_587.5) * 86_400)
            let frame = try Self.engine.earthFrame(at: Self.engine.time(at: date)), state = try station.state(at: date)
            let position = frame.toFixed.transpose * frame.fromTEME * state.position
            let error = simd_distance(position, SIMD3(v[1], v[2], v[3]))
            worst = max(worst, error)
        }
        #expect(worst < 8)
    }

    @Test func directionsAndPassesAgreeWithNASA() throws {
        let station = try station(), ground = GroundStation(Self.greenwich)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = "yyyy-MMM-dd HH:mm"
        var groups: [[(date: Date, altitude: Double)]] = [], worst = 0.0
        for row in try rows("O") {
            let date = try #require(formatter.date(from: row[1])), azimuth = Double(row[2])!, altitude = Double(row[3])!, distance = Double(row[4])! * 149_597_870.7
            let look = ground.look(at: AstronomyEngine.fromTEME(at: Self.engine.time(at: date)) * (try station.state(at: date)).position)
            func vector(_ a: Double, _ h: Double) -> SIMD3<Double> { SIMD3(cos(h * .pi / 180) * cos(a * .pi / 180), cos(h * .pi / 180) * sin(a * .pi / 180), sin(h * .pi / 180)) }
            worst = max(worst, simd_distance(vector(azimuth, altitude) * distance, vector(look.direction.azimuth, look.direction.altitude) * look.distance))
            // The sky map takes a shorter way to the same place.
            let sighting = try #require(try SkyWatch(engine: Self.engine, station: ground, date: date).sighting(of: station))
            let seen = HorizontalCoordinates(direction: sighting.direction)
            worst = max(worst, simd_distance(vector(azimuth, altitude) * distance, vector(seen.azimuth, seen.altitude) * sighting.distance))
            if let last = groups.last?.last, date.timeIntervalSince(last.date) < 90 { groups[groups.count - 1].append((date, altitude)) } else { groups.append([(date, altitude)]) }
        }
        #expect(worst < 8)

        let interval = DateInterval(start: formatter.date(from: "2026-Dec-24 18:00")!, end: formatter.date(from: "2026-Dec-26 18:00")!)
        let passes = try PassFinder(engine: Self.engine, place: Self.greenwich, interval: interval).passes(of: station)
        let expected = groups.filter { $0.contains { $0.altitude > 10 } }
        #expect(passes.count == expected.count)
        for (pass, group) in zip(passes, expected) {
            let above = group.filter { $0.altitude > 10 }
            #expect(pass.rise.date <= above[0].date && above[0].date.timeIntervalSince(pass.rise.date) < 63)
            #expect(pass.set.date >= above.last!.date.addingTimeInterval(-3) && pass.set.date.timeIntervalSince(above.last!.date) < 63)
            #expect(pass.highest.direction.altitude > above.map(\.altitude).max()! - 0.4)
        }
    }

    /// The path drawn on the sky map agrees with the pass worked out for the list, also about Earth's shadow.
    @Test func tracksAgreeWithPasses() throws {
        let station = try station(), interval = DateInterval(start: station.elements.epoch, duration: 5 * 86_400)
        let sydney = GeographicLocation(latitude: -33.8688, longitude: 151.2093)!
        var entering = 0, leaving = 0
        for (place, pass) in try [Self.greenwich, sydney].flatMap({ place in try PassFinder(engine: Self.engine, place: place, interval: interval).passes(of: station, onlyVisible: true).map { (place, $0) } }) {
            let ground = GroundStation(place)
            let track = try SkyWatch(engine: Self.engine, station: ground, date: pass.highest.date).track(of: station, engine: Self.engine, step: 10, limit: 1_800)
            #expect(track.first!.date < pass.rise.date && track.last!.date > pass.set.date)
            #expect(abs(track.map(\.sighting.altitude).max()! - pass.highest.direction.altitude) < 0.01)
            if pass.visible!.from.date > pass.rise.date + 40 {
                // Either it was still in the shadow, or the sky not yet dark.
                let before = track.filter { $0.date < pass.visible!.from.date - 60 }
                if before.contains(where: { $0.sighting.sunlight == .none }) { leaving += 1 }
            }
            if pass.endsInShadow {
                entering += 1
                let end = pass.visible!.until.date
                #expect(track.filter { $0.date > pass.visible!.from.date + 1 && $0.date < end - 1 }.allSatisfy { $0.sighting.sunlight == .full })
                #expect(track.filter { $0.date > end + 60 }.allSatisfy { $0.sighting.sunlight == .none })
            }
        }
        #expect(entering + leaving > 2, "\(entering) \(leaving)")
    }

    @Test func groundPointsAndSunlight() throws {
        let ground = GroundStation(Self.greenwich), up = SIMD3(ground.toHorizon[0].z, ground.toHorizon[1].z, ground.toHorizon[2].z)
        let point = GroundPoint(below: ground.position + up * 400)
        #expect(abs(point.latitude - 51.4779) < 1e-6 && abs(point.longitude + 0.0015) < 1e-6 && abs(point.altitude - 400.047) < 1e-3)
        #expect(abs(ground.look(at: ground.position + up * 400).direction.altitude - 90) < 1e-5)
        let sun = SIMD3(1.496e8, 0, 0)
        #expect(Sunlight(at: SIMD3(-6_800, 0, 0), sun: sun) == .none && Sunlight(at: SIMD3(6_800, 0, 0), sun: sun) == .full)
        #expect(Sunlight(at: SIMD3(-6_800, 6_350, 0), sun: sun) == .partial && Sunlight(at: SIMD3(-6_800, 6_500, 0), sun: sun) == .full)
    }

    /// A satellite that seems to stand still has one pass that never ends.
    @Test func geostationarySatellitesStayUp() throws {
        let start = Date(timeIntervalSince1970: 1_798_200_000)
        let elements = MeanElements(name: "GEO", designator: "", catalogueNumber: 1, epoch: start, meanMotion: 1.00273791, eccentricity: 0.0002, inclination: 0.05,
                                    ascendingNode: 0, argumentOfPerigee: 0, meanAnomaly: AstronomyEngine.siderealDegrees(at: Self.engine.time(at: start)), drag: 0)
        let passes = try PassFinder(engine: Self.engine, place: Self.greenwich, interval: DateInterval(start: start, duration: 86_400)).passes(of: SGP4(elements))
        #expect(passes.count == 1 && passes[0].rise.date == start && passes[0].set.date.timeIntervalSince(start) > 86_300)
        #expect(abs(passes[0].highest.direction.altitude - 31) < 1 && abs(passes[0].highest.direction.azimuth - 180) < 1)
    }
}
