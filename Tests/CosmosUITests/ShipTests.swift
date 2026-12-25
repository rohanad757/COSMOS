import CosmosAstronomy
import CosmosCore
import CosmosJourney
import CosmosRendering
@testable import CosmosUI
import Foundation
import simd
import SwiftUI
import Testing

private let resources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources")
private let engine = Result {
    AstronomyEngine(kernel: try SPKKernel(contentsOf: resources.appending(path: "Ephemeris/de440s.bsp")),
                    earthOrientation: try EarthOrientationTable(contentsOf: resources.appending(path: "EarthOrientation/finals2000A.all")))
}
private let catalogue = Result { try StarCatalogue(contentsOf: resources.appending(path: "Stars/hipparcos.stars")) }
private let size = CGSize(width: 1_000, height: 700)
private let evening = Date(timeIntervalSince1970: 1_798_149_600)

/// Flies the ship picture by picture, as the app does.
@MainActor @Suite struct ShipTests {
    private func model(near body: SolarSystemBody? = .earth, rate: Double = 1) throws -> SolarSystemModel {
        let model = SolarSystemModel(engine: try engine.get(), catalogue: try catalogue.get())
        model.setDate(evening)
        model.setRate(rate)
        if let body { model.go(to: body, now: .now - 10) }
        return model
    }

    private func index(_ body: SolarSystemBody) -> Int { SolarSystemBody.allCases.firstIndex(of: body)! }

    /// Draws 60 pictures a second, or fewer, and returns the last. `look` sees each one.
    @discardableResult
    private func run(_ model: SolarSystemModel, from start: Date, seconds: Double, pictures: Double = 60, look: (SolarSystemScene) -> Void = { _ in }) throws -> SolarSystemScene {
        var scene = try model.scene(size: size, now: start)
        for frame in 0...Int(seconds * pictures) {
            scene = try model.scene(size: size, now: start + Double(frame) / pictures)
            look(scene)
        }
        return scene
    }

    @Test func boardingAndLeavingDoNotChangeThePicture() throws {
        for body in [SolarSystemBody.earth, .saturn, .sun] {
            let model = try model(near: body, rate: 0), now = Date.now
            let before = try model.scene(size: size, now: now)
            model.board(now: now)
            let aboard = try model.scene(size: size, now: now)
            model.leaveShip(now: now)
            let after = try model.scene(size: size, now: now)
            for scene in [aboard] + (model.timeUntilNextFrame == 0 ? [after] : []) { // with "Reduce motion" the camera jumps on purpose
                for (a, b) in zip(before.bodies, scene.bodies) { #expect(simd_distance(a.centre, b.centre) < 1e-9 * simd_length(a.centre) + 1e-3) }
                #expect(simd_distance(before.toView * SIMD3(1, 2, 3), scene.toView * SIMD3(1, 2, 3)) < 1e-9)
            }
            #expect(model.ship == nil)
        }
    }

    @Test(arguments: [SolarSystemBody.moon, .mars, .saturn])
    func aScientificJourneyTakesDistanceDividedBySpeed(to body: SolarSystemBody) async throws {
        let model = try model(), start = Date.now
        model.board(now: start)
        let speed = 0.1 * TravelTime.lightSpeed
        model.setSpeed(speed)
        model.launch(to: .body(body), now: start)
        guard case .scientific(let journey) = model.flight?.journey else { Issue.record("no journey"); return }
        // Independent of the solver: the distance between the planets, less what the ends beside them can make up.
        let state = try engine.get().solarSystem(at: engine.get().time(at: evening)), distance = state.distance(.earth, body)
        #expect(abs(journey.route.length - distance) < 6 * (SolarSystemBody.earth.radius + body.radius * 2.3) + 60 * journey.duration)
        #expect(abs(journey.duration - journey.route.length / speed) < 1e-3)
        let watching = journey.duration / model.clock.rate
        #expect((3...80).contains(watching))
        let scene = try run(model, from: start, seconds: watching + 3, pictures: 12)
        #expect(model.flight?.journey == nil && model.flight?.place.reference == .body(body))
        // Beside the planet as it is now, looking at it.
        let centre = scene.bodies[index(body)].centre
        #expect(abs(simd_length(centre) / simd_length(journey.destination.offset) - 1) < 1e-6)
        #expect(simd_normalize(scene.toView * centre).z > 0.999_9)
        #expect(simd_dot(simd_normalize(scene.bodies[index(body)].toSun), -simd_normalize(centre)) > 0.5)
        await Task.yield(); await Task.yield()
        #expect(model.clock.rate == 1 && model.ship?.message?.hasPrefix("Arrived at \(Landmark.body(body).nameInText)") == true)
    }

    @Test(arguments: [SolarSystemBody.moon, .jupiter, .pluto, .sun])
    func aCinematicJourneyEndsBesideTheBodyWithoutJumps(to body: SolarSystemBody) throws {
        let model = try model(), start = Date.now
        model.board(now: start)
        model.setStyle(.cinematic)
        model.launch(to: .body(body), now: start)
        guard case .cinematic(let journey, _) = model.flight?.journey else { Issue.record("no journey"); return }
        var distances: [Double] = [], turns: [Double] = [], before: SIMD3<Double>?
        let scene = try run(model, from: start, seconds: journey.duration + 3) { scene in
            let centre = scene.toView * scene.bodies[index(body)].centre
            distances.append(simd_length(centre))
            if let before { turns.append(acos(min(1, simd_dot(simd_normalize(before), simd_normalize(centre)))) * 180 / .pi) }
            before = centre
        }
        #expect(abs(simd_length(scene.bodies[index(body)].centre) / simd_length(journey.destination.offset) - 1) < 1e-6)
        #expect(zip(distances, distances.dropFirst()).allSatisfy { $1 / $0 > 0.8 && $1 / $0 < 1.05 })
        // At 60 pictures a second, turning by up to 9° each is still a pan of a third of a second.
        #expect(turns.max()! < 9, "\(turns.max()!)")
        // Fast enough to be worth a warning, except to the Moon.
        #expect(model.flight?.journey == nil)
    }

    @Test func keysMoveTheShipWhereItLooks() throws {
        let model = try model(), start = Date.now
        model.board(now: start)
        model.setSpeed(192)
        let first = try run(model, from: start, seconds: 0.5)
        let earth = first.bodies[index(.earth)].centre
        model.hold(.forward, true)
        let moved = try run(model, from: start + 0.5, seconds: 4)
        // Earth comes nearer by speed times time, less the fraction of a second in which the ship speeds up.
        let covered = simd_length(earth) - simd_length(moved.bodies[index(.earth)].centre)
        #expect(covered > 192 * 3.5 && covered < 192 * 4)
        #expect(model.timeUntilNextFrame == 0)
        model.hold(.forward, false)
        model.hold(.left, true)
        let left = try run(model, from: start + 4.5, seconds: 3)
        #expect((left.toView * left.bodies[index(.earth)].centre).x > 400) // Earth moves to the right
        model.releaseKeys()
        try run(model, from: start + 7.5, seconds: 4)
        #expect(model.flight?.velocity == .zero && model.timeUntilNextFrame == 1)
    }

    @Test func upAndDownAndFaster() throws {
        for (action, sign) in [(FlightAction.up, 1.0), (.down, -1)] {
            var covered: [Double] = []
            for boost in [false, true] {
                let model = try model(), start = Date.now
                model.board(now: start)
                model.setStyle(.cinematic)
                let before = try model.scene(size: size, now: start)
                model.hold(action, true)
                model.hold(.boost, boost)
                let after = try run(model, from: start, seconds: 1)
                covered.append(sign * (after.toView * (before.bodies[index(.sun)].centre - after.bodies[index(.sun)].centre)).y)
            }
            #expect(covered[0] > 1_000 && covered[1] > 3 * covered[0])
        }
    }

    @Test func theShipCannotFlyIntoTheGround() async throws {
        let model = try model(near: .mars), start = Date.now
        model.board(now: start)
        model.hold(.forward, true)
        let scene = try run(model, from: start, seconds: 5)
        #expect(simd_length(scene.bodies[index(.mars)].centre) / SolarSystemBody.mars.radius > ShipPlace.closest - 1e-6)
        await Task.yield(); await Task.yield()
        #expect(model.ship?.message == "The ship stopped just above Mars.")
    }

    @Test func pausingStopsShipAndPlanetsTogether() throws {
        let model = try model(), start = Date.now - 2
        model.board(now: start)
        model.launch(to: .mars, now: start)
        let rate = model.clock.rate
        try run(model, from: start, seconds: 2)
        model.setShipPaused(true)
        let a = try model.scene(size: size, now: .now + 1), b = try model.scene(size: size, now: .now + 60)
        #expect(model.clock.isPaused && simd_distance(a.bodies[0].centre, b.bodies[0].centre) < 1e-6 && model.ship?.isPaused == true)
        model.setShipPaused(false)
        #expect(model.clock.rate == rate && model.flight?.journey != nil && model.ship?.isPaused == false)
    }

    @Test func steeringEndsAJourneyAndLookingAroundDoesNot() throws {
        let model = try model(), start = Date.now
        model.board(now: start)
        model.launch(to: .mars, now: start)
        try run(model, from: start, seconds: 1)
        model.turn(x: 100, y: 0)
        #expect(model.flight?.journey != nil && model.flight?.follows == nil)
        model.follow(.mars)
        let scene = try run(model, from: start + 1, seconds: 4)
        #expect(simd_normalize(scene.toView * scene.bodies[index(.mars)].centre).z > 0.999)
        model.hold(.backward, true)
        #expect(model.flight?.journey == nil && model.ship != nil)
    }

    @Test func anotherSpeedOrStyleContinuesFromHere() throws {
        let model = try model(), start = Date.now - 1
        model.board(now: start)
        model.launch(to: .body(.saturn), now: start)
        try run(model, from: start, seconds: 1)
        let place = try #require(model.flight?.place)
        model.setSpeed(0.5 * TravelTime.lightSpeed)
        guard case .scientific(let journey) = model.flight?.journey else { Issue.record("no journey"); return }
        #expect(journey.speed == 0.5 * TravelTime.lightSpeed && journey.start == place)
        model.setStyle(.cinematic)
        guard case .cinematic = model.flight?.journey else { Issue.record("not cinematic"); return }
        #expect(model.clock.rate == 1)
    }

    @Test func anotherDateDoesNotLoseTheShip() throws {
        let model = try model()
        model.board()
        model.setDate(evening + 200 * 86_400)
        let scene = try model.scene(size: size)
        #expect(abs(simd_length(scene.bodies[index(.earth)].centre) / SolarSystemBody.earth.radius - 5) < 0.01)
        model.launch(to: .mars)
        model.setDate(evening)
        #expect(model.flight?.journey == nil && model.ship?.message?.contains("date") == true)
    }

    @Test func aJourneyPastTheLastDateIsRefusedWithAReason() throws {
        let model = try model()
        model.board()
        model.setDate(SimulationClock.range.upperBound - 3_600)
        model.launch(to: .body(.pluto))
        #expect(model.flight?.journey == nil && model.ship?.message?.contains("2149") == true)
    }

    /// Slowly past Pluto, 5 billion kilometres from the Sun, its picture must move evenly.
    @Test func thereIsNoJitterFarFromTheSun() throws {
        let model = try model(near: .pluto), start = Date.now
        model.board(now: start)
        model.setSpeed(192)
        model.hold(.right, true)
        try run(model, from: start, seconds: 3)
        var xs: [Double] = []
        try run(model, from: start + 3, seconds: 1) { scene in
            OrbitCamera.project(scene.toView * scene.bodies[index(.pluto)].centre, in: size).map { xs.append($0.x) }
        }
        let steps = zip(xs.dropFirst(), xs.dropFirst(2)).map { $1 - $0 }, mean = steps.reduce(0, +) / Double(steps.count)
        #expect(steps.count > 50 && mean < -0.05 && steps.allSatisfy { abs($0 - mean) < 0.05 }, "\(mean)")
    }

    @Test func travelTimesAreTheKnownOnes() throws {
        let model = try model()
        model.board()
        let facts = try #require(try model.travelFacts(to: .sun, at: .now))
        #expect(facts.times.map(\.label) == ["Light", "Parker Solar Probe’s record", "Voyager 1"])
        // 0.984 AU on 25 December: 8 min 11 s for light, 8.9 days at 192 km/s, 100 days at 17 km/s.
        #expect(facts.times[0].value == "8.18 minutes" && facts.times[1].value == "8.87 days" && facts.times[2].value == "100 days", "\(facts.times.map(\.value))")
        #expect(PositionText.speed(29_979.2458) == "29,979 km/s, 10% of light speed" || Locale.current.identifier != "en_US")
        #expect(PositionText.travelTime(8.4 * 31_557_600) == "8.4 years")
    }

    @Test func timeRunsAtASpeedThatCanBeWatched() {
        let rates = SimulationClock.speeds.map(\.rate)
        #expect(SolarSystemModel.rate(for: 4_800, among: rates) == 600 || SolarSystemModel.rate(for: 4_800, among: rates) == 60)
        #expect(SolarSystemModel.rate(for: 1, among: rates) == 1)
        #expect(SolarSystemModel.rate(for: 1e9, among: rates) == 604_800)
    }

    /// Saves pictures if COSMOS_SNAPSHOTS names a folder.
    @Test func drawsTheCockpit() async throws {
        let model = try model(), start = Date.now
        let context = try MetalContext(shaderSource: String(contentsOf: resources.appending(path: "Shaders/SolarSystem.metal"), encoding: .utf8))
        let stars = try catalogue.get().stars
        let maps = SurfaceMapStore(context: context) { resources.appending(path: "Maps/\($0).jpg") }
        let renderer = try SolarSystemRenderer(context: context, stars: GalaxyDrawing.appearance(of: stars), distances: GalaxyDrawing.distances(of: stars), maps: maps, galaxies: GalaxyDrawing.shapes())
        try await SolarSystemTests.addSpaceTextures(to: renderer, context: context)
        _ = try model.scene(size: size, now: start)
        await model.finishRefreshing()
        renderer.setDirections(model.stars)
        model.board(now: start)
        model.launch(to: .body(.saturn), now: start)
        let folder = ProcessInfo.processInfo.environment["COSMOS_SNAPSHOTS"].map { URL(filePath: $0) }
        func save(_ name: String, _ scene: SolarSystemScene) async throws {
            for _ in 0..<2 { _ = try renderer.render(scene, size: size, scale: 2); await maps.finishLoading() }
            let picture = try renderer.render(scene, size: size, scale: 2)
            #expect(picture.pixels.contains { $0 > 100 })
            try folder.map { try Data(picture.pixels).write(to: $0.appending(path: "ss-\(name).bgra")) }
        }
        try await save("leaving", run(model, from: start, seconds: 1.2))
        try await save("arriving", run(model, from: start + 1.2, seconds: 60, pictures: 12))
        model.setDate(evening); model.setRate(1, at: start + 62); model.launch(to: .mars, now: start + 62); _ = try model.scene(size: size, now: start + 70)
        model.publish(now: start + 70)
        let ship = try #require(model.ship)
        for (name, view) in [("instruments", AnyView(ShipInstruments(ship: ship, timeRuns: true, timeZone: .gmt).padding(14))),
                             ("panel", AnyView(ShipPanel(model: model, ship: ship, now: start + 70).font(.callout).padding(12).frame(width: 260))),
                             ("pause", AnyView(ShipPauseMenu(model: model) {}))] {
            let host = NSHostingView(rootView: view.background(Theme.background).environment(\.colorScheme, .dark))
            host.appearance = NSAppearance(named: .darkAqua)
            host.frame = CGRect(origin: .zero, size: host.fittingSize)
            host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize.height > 100)
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try folder.map { try bitmap.representation(using: .png, properties: [:])?.write(to: $0.appending(path: "ship-\(name).png")) }
        }
        #expect(ship.journey?.destination == .mars && ship.journey!.covered > 0)
        }

    // MARK: Beyond the solar system

    @Test(arguments: DistantPlace.allCases)
    func aCinematicFlightEndsBesideADistantPlace(_ place: DistantPlace) throws {
        let model = try model(), start = Date.now
        model.board(now: start)
        model.setStyle(.cinematic)
        model.launch(to: .distant(place), now: start)
        guard case .cinematic(let journey, _) = model.flight?.journey else { Issue.record("no journey"); return }
        let scene = try run(model, from: start, seconds: journey.duration + 2, pictures: 12)
        #expect(model.flight?.journey == nil)
        model.publish(now: start + journey.duration + 2)
        let state = try model.state(at: .now), flight = try #require(model.flight)
        let direction = simd_normalize(scene.toView * (state.position(of: .distant(place)) - flight.place.position(in: state)))
        #expect(direction.z > 0.999_9)
        #expect(model.landmark(at: CGPoint(x: size.width / 2, y: size.height / 2)) == .distant(place))
        let expected = place == .milkyWay ? "Outside the Milky Way, at rest relative to the Sun" : place == .andromeda ? "Near the Andromeda Galaxy and moving along with it" : "Near \(place.name) and moving along with it"
        #expect(model.ship?.surroundings == expected)
        #expect(model.ship?.showsGalaxies == (place != .proximaCentauri))
        // Never "89,000 light-years from Uranus".
        #expect(place == .milkyWay ? model.ship?.nearest == .sun : model.ship?.nearest == .distant(place))
        // And back out of the ship, in one step.
        model.leaveShip(now: start + 200)
        #expect(model.ship == nil && model.selection == nil && model.centre == .sun && model.timeUntilNextFrame == 1)
    }

    @Test func aTripThatTakesTooLongExplainsWhy() throws {
        let model = try model()
        model.board()
        model.launch(to: .sagittariusA)
        #expect(model.flight?.journey == nil)
        // 26,996 light-years at a tenth of light speed.
        #expect(model.ship?.message == "At this speed the trip takes about \(270_000.formatted()) years. COSMOS knows the planets only until 2149. Only a cinematic flight can go there.", "\(model.ship?.message ?? "")")
        // The nearest star can be reached in time, but not at one per cent of light speed.
        model.setSpeed(0.01 * TravelTime.lightSpeed)
        model.launch(to: .proximaCentauri)
        #expect(model.ship?.message?.hasSuffix("Choose a higher speed.") == true)
    }

    @Test func largeNumbersAreReadable() {
        let year = DistantPlace.kilometresPerLightYear
        #expect(PositionText.length(4.2465 * year) == "4.246 light-years" || PositionText.length(4.2465 * year) == "4.247 light-years")
        #expect(PositionText.length(26_995.6 * year) == "27,000 light-years" && PositionText.length(2.482e6 * year) == "2.48 million light-years")
        #expect(PositionText.length(0.05 * year).hasSuffix("AU"))
        #expect(PositionText.travelTime(4.4e10 * 31_557_600) == "44 billion years" && PositionText.travelTime(75_000 * 31_557_600) == "75,000 years")
        #expect(PositionText.speed(5.03e13 * 299_792.458) == "50 trillion times light speed" && PositionText.speed(240 * 299_792.458) == "240 times light speed")
    }

    @Test func thePlanetsMergeWithTheSunFromAnotherStar() throws {
        let model = try model(), start = Date.now
        model.board(now: start)
        #expect(try model.scene(size: size, now: start).bodies.count == SolarSystemBody.allCases.count + 2)
        model.setStyle(.cinematic)
        model.launch(to: .proximaCentauri, now: start)
        let scene = try run(model, from: start, seconds: 60, pictures: 12)
        #expect(scene.bodies.count == 3) // the Sun, Proxima Centauri and the black hole
        #expect(abs(simd_length(scene.fromSun) - 4.2465) < 0.001 && scene.galaxies.isEmpty)
        // Seen from there, the Sun stands in Cassiopeia, opposite to where Proxima stands for us.
        let sun = simd_normalize(scene.bodies[index(.sun)].centre), ra = atan2(sun.y, sun.x) * 180 / .pi
        #expect(abs(ra - 37.4) < 0.2 && abs(asin(sun.z) * 180 / .pi - 62.7) < 0.1)
    }

    /// Saves pictures if COSMOS_SNAPSHOTS names a folder. Also measures the slowest scenes.
    @Test func drawsDistantPlaces() async throws {
        let context = try MetalContext(shaderSource: String(contentsOf: resources.appending(path: "Shaders/SolarSystem.metal"), encoding: .utf8))
        let stars = try catalogue.get().stars
        let renderer = try SolarSystemRenderer(context: context, stars: GalaxyDrawing.appearance(of: stars), distances: GalaxyDrawing.distances(of: stars), galaxies: GalaxyDrawing.shapes())
        try await SolarSystemTests.addSpaceTextures(to: renderer, context: context)
        let folder = ProcessInfo.processInfo.environment["COSMOS_SNAPSHOTS"].map { URL(filePath: $0) }
        for (place, middle) in [(DistantPlace.proximaCentauri, 0.0), (.sagittariusA, 0.55), (.milkyWay, 0), (.andromeda, 0.8)] {
            let model = try model(), start = Date.now
            _ = try model.scene(size: size, now: start)
            await model.finishRefreshing()
            renderer.setDirections(model.stars)
            model.board(now: start)
            model.setStyle(.cinematic)
            model.launch(to: .distant(place), now: start)
            guard case .cinematic(let journey, _) = model.flight?.journey else { continue }
            var times: [(String, Double)] = middle > 0 ? [("\(place.rawValue)-way", journey.duration * middle)] : []
            times.append((place.rawValue, journey.duration + 1))
            var at = start
            for (name, time) in times {
                let scene = try run(model, from: at, seconds: start.addingTimeInterval(time).timeIntervalSince(at), pictures: 12)
                at = start + time
                let picture = try renderer.render(scene, size: size, scale: 2)
                print("DISTANT \(name) GPU \(picture.gpuTime * 1_000) ms")
                #expect(picture.pixels.contains { $0 > 100 } && picture.gpuTime < 0.03)
                try folder.map { try Data(picture.pixels).write(to: $0.appending(path: "ss-\(name).bgra")) }
            }
        }
    }
}
