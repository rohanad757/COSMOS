import CosmosAstronomy
@testable import CosmosJourney
import Foundation
import simd
import Testing

private let resources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources")
private let engine = Result {
    AstronomyEngine(kernel: try SPKKernel(contentsOf: resources.appending(path: "Ephemeris/de440s.bsp")),
                    earthOrientation: try EarthOrientationTable(contentsOf: resources.appending(path: "EarthOrientation/finals2000A.all")))
}
private let evening = Date(timeIntervalSince1970: 1_798_149_600), latest = Date(timeIntervalSince1970: 5_680_281_600)
private func state(_ date: Date) throws -> SolarSystemState { try engine.get().solarSystem(at: engine.get().time(at: date), rotation: false) }

/// Beside a body, on the side given by `direction`.
private func place(_ body: SolarSystemBody, _ direction: SIMD3<Double> = SIMD3(1, 2, 0.5), radii: Double = 5) -> ShipPlace {
    ShipPlace(reference: .body(body), offset: simd_normalize(direction) * body.radius * radii)
}
private func destination(_ body: SolarSystemBody, _ direction: SIMD3<Double> = SIMD3(-1, 1, 0.3)) -> Destination {
    Destination(.body(body), offset: place(body, direction).offset)
}

@Suite struct ScientificJourneyTests {
    @Test(arguments: TravelTime.speeds, [SolarSystemBody.moon, .mercury, .mars, .jupiter, .neptune, .pluto])
    func distanceSpeedAndTimeFitTogetherAndTheShipMeetsTheMovingBody(speed: TravelTime.Speed, body: SolarSystemBody) throws {
        let journey = try ScientificJourney(from: place(.earth), to: destination(body), speed: speed.kilometresPerSecond, at: evening, latest: latest, state: state)
        let taken = journey.arrival.timeIntervalSince(evening)
        #expect(abs(taken * speed.kilometresPerSecond / journey.route.length - 1) < 1e-6)
        // Where the planet really is then, from the ephemeris.
        let there = try state(journey.arrival), end = journey.route.point(at: .infinity)
        #expect(simd_distance(end, there[body].position + journey.destination.offset) < 0.1)
        // Halfway in time is halfway along.
        let half = evening.addingTimeInterval(taken / 2)
        #expect(abs(journey.travelled(at: half) / journey.route.length - 0.5) < 1e-6)
        let middle = try journey.place(at: half, in: state(half)).position(in: state(half))
        #expect(simd_distance(middle, journey.route.point(at: journey.route.length / 2)) < 1)
        // The straight line is the shortest way, and the detours are small.
        let straight = simd_distance(journey.route.points[0], end)
        #expect(journey.route.length >= straight * (1 - 1e-12) && journey.route.length < straight * 1.01 + 8 * SolarSystemBody.jupiter.radius)
    }

    @Test func nearlyAtLightSpeedItTakesAsLongAsLight() throws {
        let now = try state(evening), light = now.distance(.earth, .mars) / TravelTime.lightSpeed
        let journey = try ScientificJourney(from: place(.earth), to: destination(.mars), speed: 0.99 * TravelTime.lightSpeed, at: evening, latest: latest, state: state)
        #expect(abs(journey.duration * 0.99 / light - 1) < 0.001)
        // 1 / sqrt(1 - 0.99²) = 7.0888
        #expect(abs(journey.duration / TravelTime.onBoard(journey.duration, at: journey.speed) - 7.0888) < 1e-4)
        #expect(TravelTime.onBoard(100, at: 17) > 99.999_999)
    }

    @Test func aJourneyBeyondTheEphemerisIsRefused() throws {
        #expect(throws: JourneyError.arrivesTooLate) {
            try ScientificJourney(from: place(.earth), to: destination(.pluto), speed: 192, at: latest.addingTimeInterval(-86_400), latest: latest, state: state)
        }
    }

    /// The way is worked out while the user waits.
    @Test func planningNeedsFewCalculations() throws {
        for body in SolarSystemBody.allCases where body != .earth {
            for speed in TravelTime.speeds {
                var count = 0
                _ = try ScientificJourney(from: place(.earth), to: destination(body), speed: speed.kilometresPerSecond, at: evening, latest: latest) {
                    count += 1
                    return try state($0)
                }
                #expect(count < 40, "\(body) \(speed.title)")
            }
        }
    }

    @Test func outsideItsTimesTheShipIsAtTheEnds() throws {
        let journey = try ScientificJourney(from: place(.earth), to: destination(.mars), speed: 30_000, at: evening, latest: latest, state: state)
        let before = evening.addingTimeInterval(-100), after = journey.arrival.addingTimeInterval(100)
        #expect(try journey.place(at: before, in: state(before)) == journey.start)
        #expect(try journey.place(at: after, in: state(after)).offset == journey.destination.offset)
    }
}

/// Every pair of bodies, with starts and ends on several sides, at every speed.
@Suite struct ClearanceTests {
    static let sides: [SIMD3<Double>] = [SIMD3(1, 0.2, 0.1), SIMD3(-1, -0.3, 0.2), SIMD3(0.1, 1, -0.2), SIMD3(-0.2, -1, 0.1)]

    private func closest(_ position: SIMD3<Double>, _ state: SolarSystemState) -> (Double, SolarSystemBody) {
        state.bodies.map { (simd_distance(position, $0.position) / $0.body.radius, $0.body) }.min { $0.0 < $1.0 }!
    }

    @Test(arguments: SolarSystemBody.allCases)
    func noJourneyLeadsThroughABody(from: SolarSystemBody) throws {
        let now = try state(evening)
        var worst = (Double.infinity, "")
        for to in SolarSystemBody.allCases {
            for (side, direction) in Self.sides.enumerated() {
                for radii in [1.1, 5] {
                    let start = place(from, direction, radii: radii), end = destination(to, Self.sides[(side + 1) % 4])
                    let film = CinematicJourney(from: start, to: end, in: now), route = film.route(in: now)
                    for (a, b) in zip(route.points, route.points.dropFirst()) {
                        for body in now.bodies {
                            let share = min(1, max(0, simd_dot(body.position - a, b - a) / max(simd_length_squared(b - a), 1e-9)))
                            let distance = simd_distance(a + (b - a) * share, body.position) / body.body.radius
                            if distance < worst.0 { worst = (distance, "film \(from) \(to) past \(body.body)") }
                        }
                    }
                    guard side % 2 == 0 else { continue }
                    for speed in [192.0, 29_979] {
                        let journey = try ScientificJourney(from: start, to: end, speed: speed, at: evening, latest: latest, state: state)
                        // Close to both ends in small steps, where bodies are near and moving.
                        for step in 0...60 {
                            let along = min(journey.route.length, from.radius * 12) * Double(step) / 60
                            for travelled in [along, max(0, journey.route.length - along * to.radius / from.radius)] {
                                let date = evening.addingTimeInterval(travelled / speed)
                                let near = try closest(journey.route.point(at: travelled), state(date))
                                if near.0 < worst.0 { worst = (near.0, "\(speed) km/s \(from) \(to) past \(near.1)") }
                            }
                        }
                    }
                }
            }
        }
        #expect(worst.0 > 1.005, "\(worst)")
    }
}

@Suite struct CinematicJourneyTests {
    @Test(arguments: [(SolarSystemBody.earth, SolarSystemBody.moon), (.earth, .mars), (.earth, .pluto), (.sun, .mercury), (.saturn, .earth)])
    func startsAndEndsGentlyAndNeverGoesBack(from: SolarSystemBody, to: SolarSystemBody) throws {
        let now = try state(evening), film = CinematicJourney(from: place(from), to: destination(to), in: now)
        #expect((5...40).contains(film.duration))
        #expect(film.share(after: 0) == 0 && abs(film.share(after: film.duration) - 1) < 1e-12)
        #expect(film.place(after: film.duration, in: now).offset == film.destination.offset)
        let shares = (0...2_000).map { film.share(after: film.duration * Double($0) / 2_000) }
        #expect(zip(shares, shares.dropFirst()).allSatisfy { $0 <= $1 })
        // Speed has no jump: neighbouring steps differ by a few per cent once under way.
        let steps = zip(shares, shares.dropFirst()).map { $1 - $0 }
        for (a, b) in zip(steps[40...], steps[41..<1_960]) { #expect(abs(b / a - 1) < 0.06) }
        // Neither end rushes past: the distance to the destination shrinks by less than a sixth per 60th of a second.
        let length = film.route(in: now).length, near = simd_length(film.destination.offset)
        for second in stride(from: film.duration - 3, to: film.duration, by: 1 / 60) {
            let a = (1 - film.share(after: second)) * length + near, b = (1 - film.share(after: second + 1 / 60)) * length + near
            #expect((a - b) / a < 1.0 / 6)
        }
    }
}

@Suite struct ShipPlaceTests {
    @Test func aParkedShipKeepsUpWithThePlanet() throws {
        let ship = place(.mars), later = evening.addingTimeInterval(30 * 86_400)
        let moved = try simd_distance(ship.position(in: state(evening)), ship.position(in: state(later)))
        #expect(moved > 5e7) // Mars moves at about 24 km/s
        #expect(try abs(simd_distance(ship.position(in: state(later)), state(later)[.mars].position) - 5 * SolarSystemBody.mars.radius) < 1e-3)
    }

    @Test func changingTheReferenceDoesNotMoveTheShip() throws {
        let now = try state(evening)
        for body in SolarSystemBody.allCases {
            for radii in [2.0, 99, 101, 114, 116, 500] {
                let position = now[body].position + simd_normalize(SIMD3(1, 1, 1)) * body.radius * radii
                var ship = ShipPlace(reference: .sun, offset: position)
                ship.follow(now)
                #expect(simd_distance(ship.position(in: now), position) < 1e-5)
                if radii == 2 { #expect(ship.reference == .body(body)) }
            }
        }
    }

    /// It is kept a little further out than it is caught.
    @Test func theBorderHasNoFlicker() throws {
        let now = try state(evening), direction = simd_normalize(SIMD3<Double>(0, 0, 1)), radius = SolarSystemBody.mars.radius
        var ship = ShipPlace(reference: .mars, offset: direction * radius * 107)
        ship.follow(now)
        #expect(ship.reference == .mars)
        var other = ShipPlace(reference: .sun, offset: now[.mars].position + direction * radius * 107)
        other.follow(now)
        #expect(other.reference == .sun)
    }

    @Test func theShipStopsInFrontOfABody() throws {
        let now = try state(evening)
        var ship = place(.jupiter, SIMD3(1, 0, 0), radii: 40)
        #expect(ship.move(by: SIMD3(-1e9, 0, 0), in: now) == .body(.jupiter))
        #expect(ship.reference == .body(.jupiter) && abs(simd_length(ship.offset) / SolarSystemBody.jupiter.radius - ShipPlace.closest) < 1e-9)
        // Away from it, nothing is in the way.
        #expect(ship.move(by: SIMD3(1e6, 0, 0), in: now) == nil)
        #expect(ship.nearest(in: now).landmark == .body(.jupiter))
    }

    /// At Pluto, 5 billion kilometres from the Sun, slow movement must stay even.
    @Test func smallStepsStayExactFarFromTheSun() throws {
        let now = try state(evening)
        var ship = place(.pluto, SIMD3(0, 1, 0), radii: 3)
        var before = ship.offset
        for _ in 0..<600 {
            ship.move(by: SIMD3(1.0 / 60, 0, 0), in: now)
            #expect(abs((ship.offset - before).x - 1.0 / 60) < 1e-8)
            before = ship.offset
        }
    }
}

private func place(_ distant: DistantPlace, _ kilometres: Double) -> ShipPlace {
    ShipPlace(reference: .distant(distant), offset: simd_normalize(SIMD3(0.3, -1, 0.4)) * kilometres)
}

/// From a planet to another star, the middle of the galaxy and beyond.
@Suite struct DistantJourneyTests {
    static let ends: [(DistantPlace, Double)] = [(.proximaCentauri, 5e5), (.sagittariusA, 2.6e8), (.milkyWay, 1.2e18), (.andromeda, 1.8e18)]

    /// Picture by picture, out and back: no jump at any scale, although a number of 16 digits cannot tell apart points 4,000 km
    /// from each other at Andromeda's distance.
    @Test(arguments: ends)
    func flightsAreSmoothAtEveryScale(to distant: DistantPlace, away: Double) throws {
        let now = try state(evening), home = place(.earth), there = place(distant, away)
        for (start, end) in [(home, there), (there, home)] {
            let film = CinematicJourney(from: start, to: Destination(end.reference, offset: end.offset), in: now)
            #expect((15...60).contains(film.duration), "\(film.duration)")
            for place in [start, end] {
                var before: Double?, changes: [Double] = []
                for frame in 0...Int(film.duration * 60) {
                    let ship = film.place(after: Double(frame) / 60, in: now)
                    let distance = ship.reference == place.reference ? simd_length(ship.offset) : simd_distance(ship.position(in: now), now.position(of: place.reference))
                    if let before { changes.append(log(distance / before)) }
                    before = distance
                }
                // The distance changes by a steady percentage, and that percentage itself never jumps.
                #expect(changes.allSatisfy { abs($0) < 0.05 })
                #expect(zip(changes, changes.dropFirst()).allSatisfy { abs($1 - $0) < 0.004 }, "\(distant)")
            }
            #expect(film.place(after: film.duration, in: now) == end)
        }
    }

    @Test func aFlightToProximaMeetsTheMovingStar() throws {
        for (speed, years) in [(0.1, 42.4), (0.5, 8.49), (0.99, 4.29)] {
            let end = Destination(.proximaCentauri, offset: place(.proximaCentauri, 5e5).offset)
            let journey = try ScientificJourney(from: place(.earth), to: end, speed: speed * TravelTime.lightSpeed, at: evening, latest: latest, state: state)
            #expect(abs(journey.duration / 31_557_600 / years - 1) < 0.004)
            let there = try state(journey.arrival), last = journey.route.point(at: .infinity)
            #expect(simd_distance(last, end.position(in: there)) < 100)
            // It has moved on a long way since the departure.
            #expect(try simd_distance(there.position(of: .proximaCentauri), state(evening).position(of: .proximaCentauri)) > 4e9)
        }
    }

    @Test func tripsThatOutlastThePlanetaryDataAreRefused() throws {
        for (distant, share) in [(DistantPlace.proximaCentauri, 0.01), (.sagittariusA, 0.99), (.andromeda, 0.99)] {
            #expect(throws: JourneyError.arrivesTooLate) {
                try ScientificJourney(from: place(.earth), to: Destination(.distant(distant), offset: SIMD3(1e9, 0, 0)), speed: share * TravelTime.lightSpeed,
                                      at: evening, latest: latest, state: state)
            }
        }
    }

    @Test func theShipKeepsUpWithProximaAndStopsInFrontOfIt() throws {
        let ship = place(.proximaCentauri, 1e6), later = evening.addingTimeInterval(10 * 31_557_600)
        #expect(try abs(simd_distance(ship.position(in: state(later)), state(later).position(of: .proximaCentauri)) - 1e6) < 0.1)
        var falling = ship
        #expect(try falling.move(by: -ship.offset * 3, in: state(evening)) == .proximaCentauri)
        #expect(abs(simd_length(falling.offset) / DistantPlace.proximaCentauri.radius! - ShipPlace.closest) < 1e-9)
        // Slow movement beside the black hole, 27,000 light-years from the Sun, stays even.
        var slow = place(.sagittariusA, 3e8), before = slow.offset
        for _ in 0..<100 {
            #expect(try slow.move(by: SIMD3(1_000, 0, 0), in: state(evening)) == nil)
            #expect(abs((slow.offset - before).x - 1_000) < 1e-3)
            before = slow.offset
        }
    }
}
