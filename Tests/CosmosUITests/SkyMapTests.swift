import AppKit
import CosmosAstronomy
import CosmosCore
import CosmosRendering
@testable import CosmosUI
import Foundation
import simd
import Testing

private let resources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources")
private let engine = Result {
    AstronomyEngine(kernel: try SPKKernel(contentsOf: resources.appending(path: "Ephemeris/de440s.bsp")),
                    earthOrientation: try EarthOrientationTable(contentsOf: resources.appending(path: "EarthOrientation/finals2000A.all")))
}
private let constellations = Result { try ConstellationCatalogue(contentsOf: resources.appending(path: "Constellations/constellations.json")) }
private let catalogue = Result { try StarCatalogue(contentsOf: resources.appending(path: "Stars/hipparcos.stars")).named(constellations.get().starNames) }
private let deepSky = Result { try DeepSkyCatalogue(contentsOf: resources.appending(path: "DeepSky/deep-sky.json")) }
private let size = CGSize(width: 1_000, height: 700)
private let greenwich = GeographicLocation(latitude: 51.4779, longitude: 0)
/// Christmas Eve 2026, 22:00 UTC: Orion is up in Greenwich.
private let evening = Date(timeIntervalSince1970: 1_798_149_600)

@Suite struct SimulationClockTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    @Test func followsRealTimeUntilChanged() {
        var clock = SimulationClock()
        #expect(clock.isLive && clock.date(at: now) == now)
        clock.setRate(-3_600, at: now)
        #expect(!clock.isLive && clock.date(at: now) == now)
        #expect(clock.date(at: now + 10) == now - 36_000)
        clock.setRate(0, at: now + 10)
        #expect(clock.date(at: now + 99) == now - 36_000)
        clock.returnToNow()
        #expect(clock.isLive && clock.date(at: now + 5) == now + 5)
    }

    @Test func keepsRunningFromAChosenDateAndStopsAtTheEnds() {
        var clock = SimulationClock()
        clock.set(.distantPast, at: now)
        #expect(clock.date(at: now) == SimulationClock.range.lowerBound)
        clock.setRate(604_800, at: now)
        #expect(clock.date(at: now + 1e9) == SimulationClock.range.upperBound)
    }

    @Test func wholeRangeIsCoveredByTheEphemeris() throws {
        for date in [SimulationClock.range.lowerBound, SimulationClock.range.upperBound] {
            #expect(try engine.get().snapshot(at: engine.get().time(at: date), from: greenwich).bodies.count == 10)
        }
    }
}

@MainActor @Suite struct SkyMapTests {
    private func model(at place: GeographicLocation? = greenwich) async throws -> SkyMapModel {
        let model = SkyMapModel(engine: try engine.get(), catalogue: try catalogue.get(), constellations: try constellations.get(),
                                deepSky: try deepSky.get(), place: place)
        model.setDate(evening)
        model.setRate(0)
        _ = try model.scene(size: size)
        await model.finishRefreshing()
        return model
    }

    private func star(_ number: Int) throws -> SkyObject {
        .star(try #require(try catalogue.get().stars.firstIndex { $0.id == number }))
    }

    private func constellation(_ id: String) throws -> SkyObject {
        .constellation(try #require(try constellations.get().constellations.firstIndex { $0.id == id }))
    }

    private func deep(_ number: String) throws -> SkyObject { .deepSky(try #require(try deepSky.get().index(ofNumber: number))) }

    @Test(arguments: [greenwich, nil])
    func galaxiesAreDrawnAndSelectedWhereTheEngineSays(place: GeographicLocation?) async throws {
        let model = try await model(at: place), engine = try engine.get()
        for number in ["M31", "M42", "M45", "NGC 869"] {
            let object = try deep(number)
            model.follow(object)
            _ = try model.scene(size: size, now: .now + 5)
            model.stopFollowing()
            model.drag(from: CGPoint(x: 500, y: 350), to: CGPoint(x: 560, y: 300), in: size)
            let scene = try model.scene(size: size)
            guard case .deepSky(let index) = object else { return }
            let expected = try engine.position(of: deepSky.get().objects[index], at: engine.time(at: evening), from: place)
            let direction = expected.horizontal.map { SkyCamera.direction(longitude: -$0.azimuth, latitude: $0.refractedAltitude) }
                ?? SkyCamera.direction(longitude: expected.apparent.rightAscension, latitude: expected.apparent.declination)
            let point = try #require(scene.camera.project(direction, in: size))
            #expect(scene.marks.contains { hypot($0.centre.x - point.x, $0.centre.y - point.y) < 0.05 })
            #expect(model.object(at: point) == object, "\(number)")
        }
    }

    /// The outline must have the size and angle given in the catalogue: the ends of the long axis are checked on the sky itself.
    @Test func outlinesHaveTheRightSizeAndAngle() async throws {
        let model = try await model(at: nil), object = try deep("M31")
        model.follow(object)
        model.zoom(by: 20)
        let scene = try model.scene(size: size, now: .now + 5)
        let mark = try #require(scene.marks.first { hypot($0.centre.x - 500, $0.centre.y - 350) < 0.1 })
        let end = CGPoint(x: 500 + mark.semiMajor * cos(mark.angle), y: 350 - mark.semiMajor * sin(mark.angle))
        let middle = scene.camera.direction(at: CGPoint(x: 500, y: 350), in: size), tip = scene.camera.direction(at: end, in: size)
        #expect(abs(2 * asin(simd_length(tip - middle) / 2) * 180 / .pi * 60 - 177.83 / 2) < 0.3)
        // The camera's north is north of date, which differs from J2000 by a fraction of a degree here.
        let north = SkyCamera.angles(tip).latitude - SkyCamera.angles(middle).latitude
        let east = (SkyCamera.angles(tip).longitude - SkyCamera.angles(middle).longitude) * cos(SkyCamera.angles(middle).latitude * .pi / 180)
        let angle = (atan2(east, north) * 180 / .pi + 360).truncatingRemainder(dividingBy: 180)
        #expect(abs(angle - 35) < 1)
        #expect(abs(mark.semiMinor / mark.semiMajor - 69.66 / 177.83) < 0.001)
    }

    @Test func deepSkyOptionAndZoomControlWhatIsDrawn() async throws {
        let model = try await model()
        model.follow(try deep("M42"))
        let wide = try model.scene(size: size, now: .now + 5)
        #expect((5...60).contains(wide.marks.count) && wide.labels.contains { $0.text == "Pleiades" })
        model.follow(try deep("M87")) // in the Virgo cluster of galaxies
        model.options.remove(.ground)
        model.zoom(by: 20)
        #expect(try model.scene(size: size, now: .now + 5).marks.count > 20)
        model.options.remove(.deepSky)
        #expect(try model.scene(size: size).marks.isEmpty)
        #expect(model.object(at: CGPoint(x: 500, y: 350)) != (try deep("M87")))
    }

    @Test func detailsOfDeepSkyObjectsAreHonest() async throws {
        let model = try await model()
        func row(_ number: String, _ label: String) throws -> String { try #require(model.info(on: deep(number), at: evening).rows.first { $0.label == label }).value }
        #expect(try row("M31", "Constellation") == "Andromeda")
        #expect(try row("M31", "Distance") == "Not in COSMOS’s data")
        #expect(try row("M45", "Distance").hasSuffix("light-years, from its parallax"))
        #expect(try row("NGC 4889", "Distance") == "Roughly 310 million light-years, estimated from its redshift")
        #expect(try row("M88", "Magnitude").hasSuffix("in blue light"))
        #expect(try row("NGC 5138", "Magnitude").hasPrefix("Withheld"))
        #expect(try row("M31", "Catalogue number") == "M 31, NGC 224")
        #expect(try model.info(on: deep("M31"), at: evening).visibility == "Above the horizon, may be visible to the naked eye under a dark sky")
        #expect(try model.info(on: deep("NGC 5139"), at: evening).visibility == "Below the horizon")
    }

    /// The whole chain: a click on the place where the validated engine puts an object must select that object.
    @Test(arguments: [greenwich, nil])
    func clickingWhereTheEngineSaysSelectsTheObject(place: GeographicLocation?) async throws {
        let model = try await model(at: place), engine = try engine.get(), time = engine.time(at: evening)
        for number in [32_349, 27_989, 24_436, 11_767] { // Sirius, Betelgeuse, Rigel, Polaris
            let object = try star(number)
            model.follow(object)
            model.zoom(by: 3)
            _ = try model.scene(size: size, now: .now + 5) // after the turn
            model.stopFollowing()
            model.drag(from: CGPoint(x: 500, y: 350), to: CGPoint(x: 610, y: 280), in: size)
            let scene = try model.scene(size: size)

            let expected = try #require(engine.positions(of: [catalogue.get().stars.first { $0.id == number }!], at: time, from: place).first)
            let direction = expected.horizontal.map { SkyCamera.direction(longitude: -$0.azimuth, latitude: $0.refractedAltitude) }
                ?? SkyCamera.direction(longitude: expected.apparent.rightAscension, latitude: expected.apparent.declination)
            let point = try #require(scene.camera.project(direction, in: size))
            let ring = try #require(scene.sprites.last { $0.kind == .ring })
            #expect(hypot(ring.centre.x - point.x, ring.centre.y - point.y) < 0.05)
            #expect(model.object(at: point) == object)
            model.zoom(by: 1 / 3)
        }
    }

    @Test func planetsAreDrawnWhereTheEngineSays() async throws {
        let model = try await model(), engine = try engine.get()
        for expected in try engine.positions(at: engine.time(at: evening), from: greenwich) where expected.horizontal!.refractedAltitude > 1 {
            model.follow(.body(expected.body))
            let scene = try model.scene(size: size, now: .now + 5)
            let place = try #require(expected.horizontal)
            let point = try #require(scene.camera.project(SkyCamera.direction(longitude: -place.azimuth, latitude: place.refractedAltitude), in: size))
            #expect(hypot(point.x - 500, point.y - 350) < 0.05)
            #expect(model.object(at: point) == .body(expected.body))
        }
    }

    @Test func followingHoldsAStarWhileTimeRuns() async throws {
        let model = try await model()
        model.follow(try star(32_349))
        _ = try model.scene(size: size, now: .now + 5)
        model.setRate(3_600)
        let scene = try model.scene(size: size, now: .now + 1.5)
        let ring = try #require(scene.sprites.last { $0.kind == .ring })
        #expect(hypot(ring.centre.x - 500, ring.centre.y - 350) < 0.05)
    }

    /// macOS can deliver the location long after the map appears.
    @Test func followingSurvivesALocationArriving() async throws {
        let model = try await model(at: nil)
        model.follow(try star(32_349))
        model.zoom(by: 2)
        _ = try model.scene(size: size, now: .now + 5)
        model.place = greenwich
        let scene = try model.scene(size: size)
        let ring = try #require(scene.sprites.last { $0.kind == .ring })
        #expect(scene.isHorizontal && model.isFollowing && model.camera.fieldOfView == 40)
        #expect(hypot(ring.centre.x - 500, ring.centre.y - 350) < 0.05)
    }

    @Test func groundHidesObjectsFromClicksAndLabels() async throws {
        let model = try await model()
        let sun = SkyObject.body(.sun) // well below the horizon at 22:00
        model.follow(sun)
        var scene = try model.scene(size: size, now: .now + 5)
        #expect(model.object(at: CGPoint(x: 500, y: 350)) == nil)
        #expect(!scene.sprites.contains { $0.kind == .sun })
        model.options.remove(.ground)
        scene = try model.scene(size: size)
        #expect(scene.sprites.contains { $0.kind == .sun })
        #expect(model.object(at: CGPoint(x: 500, y: 350)) == sun)
    }

    /// The Moon's bright side must face the Sun on screen, whatever the camera does.
    @Test func moonlightComesFromTheSun() async throws {
        let model = try await model(at: nil)
        for day in stride(from: 3.0, to: 28, by: 5) {
            model.setDate(evening + day * 86_400)
            model.follow(.body(.moon))
            let scene = try model.scene(size: size, now: .now + 5)
            let snapshot = try model.engine.snapshot(at: model.engine.time(at: evening + day * 86_400), from: nil)
            let moon = try #require(snapshot.bodies.first { $0.body == .moon }), sun = try #require(snapshot.bodies.first { $0.body == .sun })
            let sprite = try #require(scene.sprites.first { $0.centre.x.rounded() == 500 && $0.kind == .lit })
            #expect(abs(Double(sprite.light.z) - cos(moon.phaseAngle * .pi / 180)) < 1e-5)
            // A step from the Moon towards the Sun along the sky must go the way the light comes from.
            let seen = snapshot.frame.toEquatorial * simd_normalize(moon.direction + 0.01 * simd_normalize(sun.direction - moon.direction))
            let step = try #require(scene.camera.project(seen, in: size))
            #expect((step.x - 500) * Double(sprite.light.x) + (350 - step.y) * Double(sprite.light.y) > 0)
        }
    }

    /// At this moment the Moon's edge is passing in front of HIP 34532.
    @Test func starsBehindTheMoonHaveNoLabel() async throws {
        let model = try await model()
        model.follow(.body(.moon))
        model.zoom(by: 80)
        let labels = try model.scene(size: size, now: .now + 5).labels.map(\.text)
        #expect(labels.contains("HIP 34567") && !labels.contains("HIP 34532"))
    }

    /// Sends real AppKit events to the view, in a window that is never shown.
    @Test func mouseTrackpadAndKeysControlTheMap() async throws {
        let model = try await model()
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: true)
        let view = SkyMetalView(model: model)
        window.contentView = view
        /// `point` counts from the top left, as the map does.
        func mouse(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: point.x, y: size.height - point.y), modifierFlags: [], timestamp: 0,
                                            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        func key(_ characters: String) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                          characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 0))
        }

        // Dragging carries the sky along with the pointer and selects nothing.
        let from = CGPoint(x: 400, y: 300), to = CGPoint(x: 520, y: 380)
        let grabbed = model.camera.direction(at: from, in: size)
        view.mouseDown(with: try mouse(.leftMouseDown, from))
        view.mouseDragged(with: try mouse(.leftMouseDragged, CGPoint(x: 450, y: 330)))
        view.mouseDragged(with: try mouse(.leftMouseDragged, to))
        view.mouseUp(with: try mouse(.leftMouseUp, to))
        let landed = try #require(model.camera.project(grabbed, in: size))
        #expect(hypot(landed.x - to.x, landed.y - to.y) < 3)
        #expect(model.selection == nil)

        // A click selects what is under it.
        let scene = try model.scene(size: size)
        let aldebaran = try #require(scene.labels.first { $0.text == "Aldebaran" })
        view.mouseDown(with: try mouse(.leftMouseDown, aldebaran.anchor))
        view.mouseUp(with: try mouse(.leftMouseUp, aldebaran.anchor))
        #expect(model.selection == (try star(21_421)))

        // Scrolling up zooms in.
        let before = model.camera.fieldOfView
        let scroll = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 40, wheel2: 0, wheel3: 0))
        view.scrollWheel(with: try #require(NSEvent(cgEvent: scroll)))
        #expect(model.camera.fieldOfView < before)

        let azimuth = model.camera.longitude
        view.keyDown(with: try key(String(UnicodeScalar(NSRightArrowFunctionKey)!)))
        #expect(model.camera.longitude != azimuth)
        view.keyDown(with: try key(" "))
        #expect(!model.clock.isPaused)
        view.keyDown(with: try key("\u{1B}"))
        #expect(model.selection == nil)
    }

    @Test func searchFindsNamesAndNumbers() async throws {
        let model = try await model()
        #expect(model.search("jup").first == .body(.jupiter))
        #expect(model.search("SIRIUS") == [try star(32_349)])
        #expect(model.search("hip 87937") == [try star(87_937)])
        #expect(model.search("87937") == [try star(87_937)])
        #expect(model.search("mars").first == .body(.mars))
        let orion = try constellation("Ori")
        #expect(model.search("orion").first == orion && model.search("ori").contains(orion))
        #expect(model.search("great bear") == [try constellation("UMa")])
        #expect(model.search("CMa") == [try constellation("CMa")])
        #expect(model.search("bootes").first == (try constellation("Boo"))) // Boötes
        let andromeda = try deep("M31")
        #expect(model.search("M31") == [andromeda] && model.search("ngc 224") == [andromeda])
        #expect(model.search("andromeda") == [try constellation("And"), andromeda])
        #expect(model.search("ring nebula").first == (try deep("M57")))
        #expect(model.search("").isEmpty && model.search("nothing here").isEmpty)
    }

    @Test func detailsAgreeWithTheEngine() async throws {
        let model = try await model()
        let sirius = try model.info(on: star(32_349), at: evening)
        #expect(sirius.name == "Sirius")
        #expect(sirius.visibility.hasPrefix("Above the horizon, visible to the naked eye"))
        #expect(sirius.rows.contains { $0.value == "HIP 32349" })
        let sun = try model.info(on: .body(.sun), at: evening)
        #expect(sun.visibility == "Below the horizon" && sun.warning != nil)
        #expect(model.caveat(at: evening) == nil)
        #expect(model.caveat(at: evening - 36_000)?.contains("Sun is up") == true) // noon
    }

    @Test func visibilityConsidersDaylightAndBrightness() {
        #expect(SkyMapModel.visibility(altitude: nil, sunAltitude: nil, magnitude: 1, isSun: false).contains("location"))
        #expect(SkyMapModel.visibility(altitude: 20, sunAltitude: 5, magnitude: 1, isSun: false).contains("daylight"))
        #expect(SkyMapModel.visibility(altitude: 20, sunAltitude: -10, magnitude: 7, isSun: false).contains("twilight"))
        #expect(SkyMapModel.visibility(altitude: 20, sunAltitude: -40, magnitude: 7.7, isSun: false).contains("binoculars"))
        #expect(SkyMapModel.visibility(altitude: 20, sunAltitude: -40, magnitude: 13.9, isSun: false).contains("telescope"))
    }

    @Test func constellationsAreNamedInsideTheirBorders() async throws {
        let model = try await model(), all = try constellations.get()
        #expect(model.directions.constellations.count == 88)
        for (index, place) in model.directions.constellations.enumerated() {
            #expect(all.constellation(at: place).id == all.constellations[index].id)
        }
        // Lines start and end at their stars.
        let ends = Set(all.constellations.flatMap { $0.figure.flatMap { [$0.x, $0.y] } })
        let drawn = Set(model.directions.figures)
        for (index, star) in model.catalogue.stars.enumerated() where ends.contains(star.id) { #expect(drawn.contains(model.directions.stars[index])) }
    }

    @Test func detailsNameTheConstellation() async throws {
        let model = try await model()
        func row(_ object: SkyObject, _ label: String) throws -> String? { try model.info(on: object, at: evening).rows.first { $0.label == label }?.value }
        #expect(try row(star(32_349), "Constellation") == "Canis Major")
        // On Christmas Eve the Sun is in Sagittarius, whatever the zodiac sign says.
        #expect(try row(.body(.sun), "Constellation") == "Sagittarius")
        let orion = try model.info(on: constellation("Ori"), at: evening)
        #expect(orion.kind == "Constellation" && orion.visibility == "Its middle is above the horizon")
        #expect(try row(constellation("Ori"), "Brightest star")?.hasPrefix("Rigel") == true)
        #expect(try row(constellation("Ori"), "Area")?.hasPrefix(594.1.formatted(.number.precision(.fractionLength(1)))) == true)
    }

    @Test func constellationOptionsControlThePicture() async throws {
        let model = try await model()
        model.follow(try constellation("Tau"))
        model.options = [.constellationNames, .constellationLines]
        var scene = try model.scene(size: size, now: .now + 5)
        #expect(scene.showsFigures && !scene.showsBorders && scene.labels.contains { $0.text == "Orion" })
        #expect(!scene.sprites.contains { $0.kind == .ring }) // a constellation is not a point
        model.options = [.constellationBorders]
        scene = try model.scene(size: size)
        #expect(!scene.showsFigures && scene.showsBorders && !scene.labels.contains { $0.text == "Orion" })
    }

    /// Real time needs few pictures; fast time needs them all.
    @Test func drawsOnlyAsOftenAsNeeded() async throws {
        let model = try await model()
        #expect(model.timeUntilNextFrame(size: size) == 1)
        model.setRate(3_600)
        #expect(model.timeUntilNextFrame(size: size) < 1 / 30)
    }

    /// Draws real skies and saves them when COSMOS_SNAPSHOTS names a folder. Also measures one frame.
    @Test func drawsTheRealSky() async throws {
        let model = try await model()
        let context = try MetalContext(shaderSource: String(contentsOf: resources.appending(path: "Shaders/Sky.metal"), encoding: .utf8))
        let renderer = try SkyRenderer(context: context, stars: catalogue.get().stars.map { SIMD4(StarColour.linearRGB(colourIndex: $0.colourIndex), Float($0.magnitude)) })
        renderer.setDirections(model.directions.stars)
        renderer.setLines(figures: model.directions.figures, borders: model.directions.borders)
        model.options = [.ground, .cardinalPoints, .planetLabels, .starNames, .constellationLines, .constellationNames, .constellationBorders, .deepSky]
        let start = ContinuousClock.now
        for _ in 0..<20 { _ = try model.scene(size: size) }
        let cpu = (ContinuousClock.now - start) / 20
        let picture = try renderer.render(model.scene(size: size), size: size, scale: 2)
        print("FRAME cpu \(cpu) gpu \(picture.gpuTime * 1_000) ms")
        #expect(picture.pixels.filter { $0 > 200 }.count > 1_000)
        guard let folder = ProcessInfo.processInfo.environment["COSMOS_SNAPSHOTS"] else { return }
        func save(_ name: String) throws {
            let pixels = try renderer.render(model.scene(size: size, now: .now + 5), size: size, scale: 2).pixels
            try Data(pixels).write(to: URL(filePath: folder).appending(path: name))
        }
        try save("south.bgra")
        model.options = .standard
        model.follow(.body(.moon)); model.zoom(by: 80)
        try save("moon.bgra")
        model.follow(.body(.saturn)); model.zoom(by: 1 / 8)
        try save("saturn.bgra")
        model.follow(try constellation("Ori")); model.zoom(by: 1 / 6)
        try save("orion.bgra")
        model.follow(try deep("M87")); model.zoom(by: 5); model.options.remove(.ground)
        try save("virgo.bgra")
        model.follow(try deep("M31")); model.zoom(by: 2)
        try save("andromeda.bgra")
    }
}
