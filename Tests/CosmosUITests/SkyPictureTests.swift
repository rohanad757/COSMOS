import AppKit
import CosmosAstronomy
import CosmosCore
import CosmosMissions
import CosmosOrbits
import CosmosRendering
@testable import CosmosUI
import Foundation
import simd
import SwiftUI
import Testing

private let size = CGSize(width: 1_000, height: 700)
private let greenwich = GeographicLocation(latitude: 51.4779, longitude: 0)!

/// The finished map with every part it has in the app: air, landscape, Milky Way, 2.5 million stars, drawings and the survey.
@MainActor @Suite(.serialized) struct SkyPictureTests {
    /// Only for looking at sharper images by hand: COSMOS_ONLINE names a folder that keeps them. Otherwise the tests never use the internet.
    private static let detail = ProcessInfo.processInfo.environment["COSMOS_ONLINE"].map { TileDownloader(transport: SecureTransport(), folder: URL(filePath: $0)) }

    private func map(_ date: String, at place: GeographicLocation? = greenwich, landscape: Landscape = .hilltop) async throws -> (SkyMapModel, SkyRenderer) {
        let files = try RealFiles.environment(), (scenery, problem) = await SkyScenery.load(files)
        #expect(problem == nil)
        let model = SkyMapModel(engine: try RealFiles.engine.get(), catalogue: try RealFiles.stars.get(), constellations: try RealFiles.constellations.get(),
                                deepSky: try RealFiles.deepSky.get(), scenery: scenery, surveyDetail: Self.detail, place: place)
        await model.allowSurveyDetail(Self.detail != nil)
        model.landscape = landscape
        model.atmosphere = SkyAtmosphere.shared
        model.setDate(try Date(date, strategy: .iso8601))
        model.setRate(0)
        let (renderer, _) = try SkyMapRenderer.make(model: model, files: files)
        model.directionsChanged = { directions in
            renderer.setDirections(directions.stars)
            renderer.setLines(figures: directions.figures, borders: directions.borders)
            renderer.setArtGrids(directions.artwork)
        }
        model.deepStarsChanged = { renderer.setDeepStars($1, cell: $0) }
        _ = try model.scene(size: size)
        await model.finishRefreshing()
        for _ in 0..<200 where renderer.skyMap == nil || renderer.landscape == nil || renderer.ringScan == nil || renderer.drawings == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(renderer.skyMap != nil && renderer.landscape != nil && renderer.ringScan != nil && renderer.drawings != nil)
        return (model, renderer)
    }

    @discardableResult private func draw(_ name: String, _ model: SkyMapModel, _ renderer: SkyRenderer) async throws -> (pixels: [UInt8], gpuTime: Double) {
        _ = try model.scene(size: size, now: .now + 5)
        for _ in 0..<(Self.detail == nil ? 5 : 24) { // what is needed loads in the background
            _ = try renderer.render(model.scene(size: size, now: .now + 5), size: size, scale: 2)
            await model.finishRefreshing()
            try await Task.sleep(for: .milliseconds(250))
        }
        #expect(model.problem == nil)
        let start = ContinuousClock.now, scene = try model.scene(size: size, now: .now + 5), cpu = ContinuousClock.now - start
        let picture = try renderer.render(scene, size: size, scale: 2)
        print("SKY \(name) cpu \(cpu) gpu \((picture.gpuTime * 1_000).formatted(.number.precision(.fractionLength(1)))) ms, \(scene.deepStars.count) cells, limit \(scene.faintestAnywhere.formatted()), exposure \(scene.air?.exposure ?? 0)")
        if let folder = ProcessInfo.processInfo.environment["COSMOS_SNAPSHOTS"] { try Data(picture.pixels).write(to: URL(filePath: folder).appending(path: "sky-\(name).bgra")) }
        return picture
    }

    /// Turns there without marking it.
    private func look(at object: SkyObject, _ model: SkyMapModel) throws {
        model.follow(object)
        _ = try model.scene(size: size, now: .now + 5)
        model.select(nil)
    }

    private func object(_ number: String) throws -> SkyObject { .deepSky(try #require(try RealFiles.deepSky.get().index(ofNumber: number))) }
    private func constellation(_ id: String) throws -> SkyObject { .constellation(try #require(try RealFiles.constellations.get().constellations.firstIndex { $0.id == id })) }

    @Test func drawsDayAndNight() async throws {
        let (model, renderer) = try await map("2026-07-15T12:00:00Z")
        try await draw("day", model, renderer)
        model.setDate(try Date("2026-07-15T20:05:00Z", strategy: .iso8601))
        model.follow(.body(.sun))
        try await draw("sunset", model, renderer)
        model.setDate(try Date("2026-07-15T20:55:00Z", strategy: .iso8601))
        try await draw("twilight", model, renderer)
        model.setDate(try Date("2026-08-13T23:30:00Z", strategy: .iso8601))
        try look(at: constellation("Cyg"), model)
        model.zoom(by: 0.75)
        try await draw("night", model, renderer)
    }

    @Test func drawsCloseUps() async throws {
        let (model, renderer) = try await map("2026-12-24T22:00:00Z")
        model.follow(.body(.moon)); model.zoom(by: 80 / 0.9)
        try await draw("moon", model, renderer)
        model.zoom(by: 0.03)
        try await draw("moon-wide", model, renderer)
        model.follow(.body(.jupiter)); model.zoom(by: 3_000)
        try await draw("jupiter", model, renderer)
        model.options.remove(.ground)
        model.follow(.body(.saturn))
        try await draw("saturn", model, renderer)
        model.options = .standard
        try look(at: constellation("Ori"), model); model.zoom(by: 0.005)
        try await draw("orion", model, renderer)
        model.options.insert(.artwork)
        model.follow(try constellation("Ori")); model.zoom(by: 1 / 1.6)
        try await draw("artwork", model, renderer)
        model.options = .standard
        model.follow(try object("M45")); model.zoom(by: 14)
        try await draw("pleiades", model, renderer)
        model.follow(try object("NGC 869")); model.zoom(by: 1)
        try await draw("perseus", model, renderer)
        model.setDate(try Date("2027-01-08T20:00:00Z", strategy: .iso8601)) // new Moon
        model.zoom(by: 0.6)
        try await draw("perseus-dark", model, renderer)
        try look(at: constellation("Ori"), model); model.zoom(by: 0.12)
        try await draw("orion-dark", model, renderer)
    }

    /// Nebulae and galaxies as the survey shows them, from wide to close.
    @Test func drawsTheRealSky() async throws {
        let (model, renderer) = try await map("2027-01-08T21:00:00Z")
        model.options.remove(.ground)
        for (name, number, field) in [("orion-60", "M42", 60.0), ("orion-40", "M42", 40), ("orion-20", "M42", 20), ("orion-2", "M42", 2), ("andromeda-5", "M31", 5), ("horsehead-1", "IC 434", 1.5),
                                      ("rosette-3", "NGC 2237", 3), ("m51-05", "M51", 0.5), ("pleiades-3", "M45", 3), ("veil-5", "NGC 6995", 5), ("cygnus-30", "NGC 7000", 30), ("cygnus-60", "NGC 7000", 60)] {
            model.follow(try object(number))
            model.zoom(by: model.camera.fieldOfView / field)
            let drawn = try await draw(name, model, renderer)
            #expect(drawn.gpuTime < 0.012)
        }
    }

    /// The Space Station on its way across the stars, with its path out of Earth's shadow, and the same sky without anything selected.
    @Test func drawsSatellites() async throws {
        let satellites = try SavedOrbits.satellites.get()
        let passes = try PassFinder(engine: RealFiles.engine.get(), place: greenwich, interval: DateInterval(start: satellites[0].elements.epoch, duration: 6 * 86_400)).passes(of: satellites[0], onlyVisible: true)
        let pass = try #require(passes.filter { $0.visible!.from.date > $0.rise.date + 40 }.max { $0.visible!.highest.direction.altitude < $1.visible!.highest.direction.altitude }), date = pass.visible!.highest.date
        let (model, renderer) = try await map(date.formatted(.iso8601))
        model.timeZone = .gmt
        model.satellites.set(satellites)
        try look(at: .satellite(25_544), model)
        let all = try await draw("satellites", model, renderer)
        model.options.remove(.satellites)
        let none = try await draw("satellites-off", model, renderer)
        // In the middle of the picture, and gone without the option.
        func light(_ pixels: [UInt8]) -> Int { (696..<706).flatMap { y in (996..<1_006).map { x in Int(pixels[(y * 2_000 + x) * 4 + 1]) } }.max()! }
        #expect(light(all.pixels) > 200 && light(all.pixels) > light(none.pixels) + 60, "\(light(all.pixels)) \(light(none.pixels))")
        model.options.insert(.satellites)
        model.select(.satellite(25_544))
        try await draw("satellites-path", model, renderer)
    }

    @Test func drawsTheDesert() async throws {
        let (model, renderer) = try await map("2026-07-12T21:30:00Z", at: GeographicLocation(latitude: -30, longitude: 20), landscape: .desert)
        try look(at: .body(.moon), model)
        try look(at: constellation("Sgr"), model); model.zoom(by: 0.7)
        try await draw("desert-night", model, renderer)
        model.setDate(try Date("2026-07-13T10:00:00Z", strategy: .iso8601))
        try look(at: .body(.sun), model)
        try await draw("desert-day", model, renderer)
        model.options.insert(.redLight)
        model.setDate(try Date("2026-07-12T21:30:00Z", strategy: .iso8601))
        try await draw("desert-red", model, renderer)
    }
}

/// The GPU has its own copy of some formulas. It has to agree with the engine about what can be seen.
@MainActor @Suite struct SkyVisibilityTests {
    @Test(arguments: ["2026-07-15T12:00:00Z", "2026-07-15T20:40:00Z", "2026-12-24T22:00:00Z", "2027-01-08T22:00:00Z"])
    func theGraphicsChipAndTheEngineAgreeOnTheFaintestStar(date: String) throws {
        let engine = try RealFiles.engine.get(), snapshot = try engine.snapshot(at: engine.time(at: Date(date, strategy: .iso8601)), from: greenwich)
        let conditions = try #require(SkyConditions(snapshot, atmosphere: SkyAtmosphere.shared, darkness: .countryside))
        let context = try MetalContext(shaderSource: ShaderSource.sky.text(in: RealFiles.resources.appending(path: "Shaders")))
        for (azimuth, altitude) in [(0.0, 80.0), (120, 40), (250, 15), (300, 4)] {
            let seen = SkyCamera.direction(longitude: -azimuth, latitude: altitude), limit = conditions.faintestMagnitude(toward: seen)
            func light(_ magnitude: Double) throws -> Int {
                let renderer = try SkyRenderer(context: context, stars: [SIMD4(1, 1, 1, Float(magnitude))])
                try renderer.setAir(logLuminance: SkyAtmosphere.shared.logLuminance, size: (SkyAtmosphere.size.azimuth, SkyAtmosphere.size.altitude, SkyAtmosphere.size.sun),
                                    transmittance: SkyAtmosphere.shared.transmittance)
                // Without refraction in the frame, the star goes exactly where it is seen.
                let geometric = SkyCamera.direction(longitude: -azimuth, latitude: altitude - HorizontalCoordinates(direction: seen).refractedAltitude + altitude)
                renderer.setDirections([SIMD3<Float>(geometric)])
                var scene = SkyScene(camera: SkyCamera(longitude: -azimuth, latitude: altitude, fieldOfView: 40), fromICRS: matrix_identity_double3x3, toEquatorial: matrix_identity_double3x3,
                                     isHorizontal: true, showsGround: false, faintestMagnitude: 6.4)
                scene.faintestAnywhere = 20
                // The sky itself is left black, so that only the star shows; its brightness still counts.
                scene.air = .init(exposure: 0, naturalLight: conditions.naturalLight, artificialLight: conditions.artificialLight, sun: conditions.sun, moon: conditions.moon,
                                  sunShare: conditions.sunShare, moonShare: conditions.moonShare, sunSlice: conditions.sunSlice, moonSlice: conditions.moonSlice)
                let pixels = try renderer.render(scene, size: CGSize(width: 200, height: 200), scale: 2).pixels
                return stride(from: 1, to: pixels.count, by: 4).reduce(0) { max($0, Int(pixels[$1])) }
            }
            let nothing = try light(30)
            #expect(try light(limit - 0.35) > nothing + 15, "\(date) \(altitude)° limit \(limit)")
            #expect(try light(limit + 0.2) <= nothing + 6, "\(date) \(altitude)° limit \(limit)")
        }
    }

    /// What is behind a hill can neither be seen nor clicked, and the picture has its hills where the list of heights says.
    @Test(arguments: [Landscape.hilltop, .desert]) func hillsHideWhatIsBehindThem(landscape: Landscape) async throws {
        let files = try RealFiles.environment(), scenery = await SkyScenery.load(files).scenery, photo = try #require(scenery.landscapes[landscape])
        let model = SkyMapModel(engine: try RealFiles.engine.get(), catalogue: try RealFiles.stars.get(), constellations: nil, deepSky: nil, scenery: scenery, place: greenwich)
        model.landscape = landscape
        let (renderer, _) = try SkyMapRenderer.make(model: model, files: files)
        for _ in 0..<200 where renderer.landscape == nil { try await Task.sleep(for: .milliseconds(50)) }
        for azimuth in stride(from: 7.5, to: 360, by: 30) {
            let turned = (azimuth - model.landscapeTurn).truncatingRemainder(dividingBy: 360), column = Int(turned < 0 ? turned + 360 : turned)
            let height = photo.skyline[column]
            for (altitude, isFree) in [(height + 0.8, true), (min(photo.skyline[max(0, column - 1)...min(359, column + 1)].min()!, height) - 1.5, false)] {
                let seen = SkyCamera.direction(longitude: -azimuth, latitude: altitude), camera = SkyCamera(longitude: -azimuth, latitude: altitude, fieldOfView: 20)
                #expect(model.isBehindGround(seen, isGroundShown: true) != isFree, "\(azimuth)° \(altitude)°")
                var scene = SkyScene(camera: camera, fromICRS: matrix_identity_double3x3, toEquatorial: matrix_identity_double3x3, isHorizontal: true, showsGround: true, faintestMagnitude: -30)
                scene.landscape = .init(highest: photo.highest, lowest: photo.lowest, turn: model.landscapeTurn, reflection: photo.reflection)
                scene.groundLight = .zero
                scene.sprites = [.init(kind: .point, centre: CGPoint(x: 100, y: 100), colour: SIMD3(1, 1, 1), strength: 50)]
                let pixels = try renderer.render(scene, size: CGSize(width: 200, height: 200), scale: 2).pixels
                #expect((pixels[(200 * 400 + 200) * 4 + 1] > 128) == isFree, "\(landscape) at \(azimuth)°, \(altitude)°")
            }
        }
    }

    /// The scrubber's day goes from noon to noon on local clocks, and its twilights follow one another.
    @Test func theNightAroundAMoment() throws {
        let zone = try #require(TimeZone(identifier: "Europe/London")), evening = try Date("2026-12-24T22:00:00Z", strategy: .iso8601)
        let interval = SkyDay.interval(around: evening, in: zone)
        #expect(interval.start == (try Date("2026-12-24T12:00:00Z", strategy: .iso8601)) && interval.duration == 86_400)
        #expect(SkyDay.interval(around: try Date("2026-12-25T08:00:00Z", strategy: .iso8601), in: zone) == interval)
        let day = try SkyDay(RealFiles.engine.get(), interval: interval, from: greenwich)
        #expect(day.light.map(\.light) == [.day, .civil, .nautical, .astronomical, .night, .astronomical, .nautical, .civil, .day])
        #expect(try #require(day.darkness).contains(evening))
        // At midsummer in Greenwich the sky never gets fully dark.
        let summer = try SkyDay(RealFiles.engine.get(), interval: SkyDay.interval(around: Date("2026-06-21T22:00:00Z", strategy: .iso8601), in: zone), from: greenwich)
        #expect(summer.darkness == nil && summer.light.contains { $0.light == .astronomical })
    }
}

/// The controls over the finished sky, laid out at the sizes of a small and a large window.
@MainActor @Suite struct SkyControlsTests {
    @Test(arguments: [("large", 1_440.0, 880.0), ("small", 820, 600)]) func controlsFitTheWindow(name: String, width: Double, height: Double) async throws {
        let size = CGSize(width: width, height: height), files = try RealFiles.environment(), coordinator = AppCoordinator(environment: files)
        await coordinator.start()
        coordinator.setLocation(.manual(greenwich, TimeZone(identifier: "Europe/London")))
        let model = SkyMapModel(engine: try RealFiles.engine.get(), catalogue: try RealFiles.stars.get(), constellations: try RealFiles.constellations.get(),
                                deepSky: try RealFiles.deepSky.get(), scenery: await SkyScenery.load(files).scenery, place: greenwich)
        model.atmosphere = SkyAtmosphere.shared
        model.setDate(try Date("2027-01-08T21:00:00Z", strategy: .iso8601))
        model.setRate(0)
        _ = try model.scene(size: size)
        await model.finishRefreshing()
        let (renderer, _) = try SkyMapRenderer.make(model: model, files: files)
        renderer.setDirections(model.directions.stars)
        renderer.setLines(figures: model.directions.figures, borders: model.directions.borders)
        model.satellites.set(try SavedOrbits.satellites.get())
        model.follow(.deepSky(try #require(try RealFiles.deepSky.get().index(ofNumber: "M42"))))
        let planner = SkyPlanner()
        for _ in 0..<3 { _ = try renderer.render(model.scene(size: size, now: .now + 5), size: size, scale: 1); try await Task.sleep(for: .milliseconds(600)) }
        planner.update(model, zone: coordinator.location.timeZone, at: model.clock.date(at: .now))
        for _ in 0..<200 where planner.day == nil || planner.track == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(planner.day != nil && planner.track != nil && planner.message == nil)

        let host = NSHostingView(rootView: SkyControls(model: model, coordinator: coordinator, planner: planner).frame(width: width, height: height).environment(\.colorScheme, .dark))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [], backing: .buffered, defer: true)
        window.appearance = NSAppearance(named: .darkAqua)
        host.appearance = window.appearance
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.width <= width && host.fittingSize.height <= height, "\(host.fittingSize)")
        guard let folder = ProcessInfo.processInfo.environment["COSMOS_SNAPSHOTS"] else { return }
        try await Task.sleep(for: .milliseconds(500))
        let controls = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: controls)
        let sky = try renderer.render(model.scene(size: size), size: size, scale: 2)
        let context = try #require(CGContext(data: nil, width: Int(width) * 2, height: Int(height) * 2, bitsPerComponent: 8, bytesPerRow: Int(width) * 8, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue))
        sky.pixels.withUnsafeBytes { context.data!.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        context.draw(try #require(controls.cgImage), in: CGRect(x: 0, y: 0, width: width * 2, height: height * 2))
        try NSBitmapImageRep(cgImage: try #require(context.makeImage())).representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "controls-\(name).png"))
    }
}
