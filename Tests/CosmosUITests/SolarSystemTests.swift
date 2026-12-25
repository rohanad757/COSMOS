import CosmosAstronomy
import CosmosCore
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
/// Middle of the total solar eclipse of 2 August 2027, 10:07 UTC.
private let eclipse = Date(timeIntervalSince1970: 1_817_201_220)

@MainActor @Suite struct SolarSystemTests {
    private func model(at date: Date = evening) async throws -> SolarSystemModel {
        let model = SolarSystemModel(engine: try engine.get(), catalogue: try catalogue.get())
        model.setDate(date)
        model.setRate(0)
        _ = try model.scene(size: size)
        await model.finishRefreshing()
        return model
    }

    /// As the app does it: the Milky Way and Saturn's rings.
    static func addSpaceTextures(to renderer: SolarSystemRenderer, context: MetalContext) async throws {
        renderer.ringScan = try SpaceTextures.ringScan(contentsOf: resources.appending(path: "Space/saturn-rings.png"), context: context)
        renderer.skyMap = try await SpaceTextures.milkyWay(contentsOf: resources.appending(path: "Space/milky-way.astc"), device: context.device)
    }

    private func renderer(_ model: SolarSystemModel, maps useMaps: Bool = false) throws -> (SolarSystemRenderer, SurfaceMapStore?) {
        let context = try MetalContext(shaderSource: String(contentsOf: resources.appending(path: "Shaders/SolarSystem.metal"), encoding: .utf8))
        let stars = try catalogue.get().stars.map { SIMD4(StarColour.linearRGB(colourIndex: $0.colourIndex), Float($0.magnitude)) }
        let maps = useMaps ? SurfaceMapStore(context: context) { resources.appending(path: "Maps/\($0).jpg") } : nil
        maps?.failed = { Issue.record("\($0): \($1)") }
        let renderer = try SolarSystemRenderer(context: context, stars: stars, maps: maps)
        renderer.setDirections(model.stars)
        return (renderer, maps)
    }

    /// Long enough for any camera movement to end.
    private var later: Date { .now + 10 }

    @Test(arguments: SolarSystemBody.allCases)
    func goingToABodyShowsItInTheMiddleAtItsTrueSize(body: SolarSystemBody) async throws {
        let model = try await model()
        model.go(to: body)
        let scene = try model.scene(size: size, now: later)
        let index = try #require(SolarSystemBody.allCases.firstIndex(of: body)), drawn = scene.bodies[index]
        #expect(drawn.radius == body.radius && drawn.polarRadius == body.polarRadius)
        #expect(abs(simd_length(drawn.centre) / model.camera.distance - 1) < 1e-9)
        let point = try #require(OrbitCamera.project(scene.toView * drawn.centre, in: size))
        #expect(hypot(point.x - 500, point.y - 350) < 0.01)
        #expect(model.landmark(at: CGPoint(x: 500, y: 350)) == .body(body) && model.selection == .body(body))
        // Seen from the side that the Sun lights.
        if body != .sun { #expect(simd_dot(simd_normalize(drawn.toSun), -simd_normalize(drawn.centre)) > 0.5) }
    }

    @Test func distancesBetweenBodiesAreTrue() async throws {
        let model = try await model(), scene = try model.scene(size: size, now: later)
        let state = try engine.get().solarSystem(at: engine.get().time(at: evening)), all = SolarSystemBody.allCases
        for (i, a) in all.enumerated() { for (j, b) in all.enumerated() where i < j {
            let distance = simd_distance(scene.bodies[i].centre, scene.bodies[j].centre)
            #expect(abs(distance - state.distance(a, b)) < 0.01, "\(a.name) \(b.name)")
        } }
    }

    @Test func movingIsSmoothAndEndsWhereItShould() async throws {
        let model = try await model(), start = Date.now
        let before = try model.scene(size: size, now: start)
        model.go(to: .saturn, now: start)
        guard model.timeUntilNextFrame == 0 else { return } // "Reduce motion" is on: it jumps on purpose
        let first = try model.scene(size: size, now: start)
        #expect(simd_distance(before.bodies[0].centre, first.bodies[0].centre) < 1_000)
        // No sudden jump of the picture: Saturn's apparent size only grows steadily at the end.
        var last = 0.0
        for step in 70...100 {
            let scene = try model.scene(size: size, now: start + SolarSystemModel.moveDuration * Double(step) / 100)
            let distance = simd_length(scene.bodies[SolarSystemBody.allCases.firstIndex(of: .saturn)!].centre)
            #expect(last == 0 || distance <= last * 1.0001)
            last = distance
        }
        #expect(abs(last / model.camera.distance - 1) < 1e-6)
        _ = try model.scene(size: size, now: start + 5)
        #expect(model.timeUntilNextFrame > 1)
    }

    @Test func zoomStaysOutsideTheGround() async throws {
        let model = try await model()
        model.go(to: .mars)
        for _ in 0..<80 { model.zoom(by: 1.6) }
        #expect(model.camera.distance >= SolarSystemBody.mars.radius * 1.05 && model.camera.distance < SolarSystemBody.mars.radius * 1.2)
        for _ in 0..<80 { model.zoom(by: 1 / 1.6) }
        #expect(model.camera.distance == OrbitCamera.furthest)
    }

    @Test func orbitsRunThroughTheirBodies() async throws {
        let model = try await model()
        model.show(.whole)
        let scene = try model.scene(size: size, now: later)
        let planets: [SolarSystemBody] = SolarSystemBody.allCases.filter { ![.sun, .moon, .mercury].contains($0) } // those orbits would be specks
        #expect(scene.paths.count == planets.count)
        for (path, body) in zip(scene.paths, planets) {
            let centre = SIMD3<Float>(scene.bodies[SolarSystemBody.allCases.firstIndex(of: body)!].centre)
            let nearest = path.points.map { simd_distance(SIMD3($0.x, $0.y, $0.z), centre) }.min()!
            #expect(nearest < 2_000, "\(body.name)") // Float32 at up to 13 billion km
        }
        model.options.remove(.orbits)
        #expect(try model.scene(size: size, now: later).paths.isEmpty)
        model.options.insert(.orbits)
        model.go(to: .earth); model.zoom(by: 0.03)
        #expect(try model.scene(size: size, now: later).paths.count == 10)
    }

    @Test func worksOverTheWholeRangeOfDates() async throws {
        for date in [SimulationClock.range.lowerBound, SimulationClock.range.upperBound] {
            let model = try await model(at: date)
            model.show(.whole)
            #expect(try model.scene(size: size, now: later).bodies.count == 11)
            for body in SolarSystemBody.allCases { #expect(try !model.facts(about: .body(body), at: date).rows.isEmpty) }
        }
    }

    @Test func factsAreTheKnownOnes() async throws {
        let model = try await model()
        func value(_ label: String, _ body: SolarSystemBody) throws -> String? {
            try model.facts(about: .body(body), at: evening).rows.first { $0.label == label }?.value
        }
        #expect(try value("Distance from Sun", .earth) == "0.984 AU")
        #expect(try value("Orbital period", .mars) == "686.98 days")
        #expect(try value("Rotation period", .venus) == "243.02 days")
        #expect(try value("Axial tilt", .venus)?.contains("turns backwards") == true)
        #expect(try value("Distance from Sun", .sun) == nil)
        #expect(try value("Distance from Earth", .earth) == nil)
    }

    /// Everything together: positions, Earth's rotation, sizes and shadows must agree for the Moon's shadow to fall in the right place.
    @Test func theEclipseOf2027FallsOnEgypt() async throws {
        let model = try await model(at: eclipse)
        model.options = []
        model.go(to: .earth)
        let state = try engine.get().solarSystem(at: engine.get().time(at: eclipse))[.earth]
        func ground(_ latitude: Double, _ longitude: Double) -> SIMD3<Double> {
            let (b, l) = (latitude * .pi / 180, longitude * .pi / 180), e = 1 - pow(SolarSystemBody.earth.polarRadius / SolarSystemBody.earth.radius, 2)
            let n = SolarSystemBody.earth.radius / sqrt(1 - e * sin(b) * sin(b))
            return state.toFixed.transpose * SIMD3(n * cos(b) * cos(l), n * cos(b) * sin(l), n * (1 - e) * sin(b))
        }
        // Look straight down at the place of greatest eclipse.
        let above = SkyCamera.angles(AstronomyEngine.toEcliptic * ground(25.5, 33.2))
        model.look(longitude: above.longitude, latitude: above.latitude)
        let scene = try model.scene(size: size, now: later), pixels = try renderer(model).0.render(scene, size: size, scale: 2).pixels
        func light(_ latitude: Double, _ longitude: Double) throws -> Int {
            let point = try #require(OrbitCamera.project(scene.toView * (scene.bodies[SolarSystemBody.allCases.firstIndex(of: .earth)!].centre + ground(latitude, longitude)), in: size))
            let i = (Int(point.y * 2) * 2_000 + Int(point.x * 2)) * 4
            return Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2])
        }
        let total = try light(25.5, 33.2), cairo = try light(30.0, 31.2), far = try light(-25, 20)
        print("ECLIPSE total \(total) Cairo \(cairo) far \(far)")
        #expect(total < 90 && cairo > total + 60 && far > cairo + 60)
        // Two hours later the shadow is elsewhere.
        model.setDate(eclipse + 3 * 3_600); model.setRate(0)
        #expect(try model.scene(size: size, now: later).bodies.count == 11)
    }

    @Test func mapsShowKnownLandmarksInTheRightPlaces() async throws {
        let model = try await model(), (renderer, maps) = try renderer(model, maps: true)
        /// Looks straight down at a place in full sunlight and returns its colour. Longitude is east.
        func colour(_ body: SolarSystemBody, _ latitude: Double, _ longitude: Double) async throws -> SIMD3<Double> {
            let camera = OrbitCamera(longitude: longitude, latitude: latitude, distance: body.radius * 4), map = try #require(body.surfaceMap)
            var scene = SolarSystemScene(toView: camera.toView, solarRadius: 695_700)
            scene.bodies = [.init(centre: -camera.offset, radius: body.radius, polarRadius: body.polarRadius, toFixed: matrix_identity_double3x3,
                                  colour: map.isRelative ? body.measuredColour : .zero, toSun: camera.offset * 1e4,
                                  surface: .init(name: map.name, centreLongitude: map.centreLongitude, isPlanetographic: map.isPlanetographic, isRelative: map.isRelative))]
            _ = try renderer.render(scene, size: size, scale: 1)
            await maps?.finishLoading()
            let pixels = try renderer.render(scene, size: size, scale: 1).pixels
            var sum = SIMD3<Double>.zero
            for y in 346...354 { for x in 496...504 {
                let i = (y * 1_000 + x) * 4
                sum += SIMD3(Double(pixels[i + 2]), Double(pixels[i + 1]), Double(pixels[i]))
            } }
            return sum / 81
        }
        func light(_ body: SolarSystemBody, _ latitude: Double, _ longitude: Double) async throws -> Double {
            try await colour(body, latitude, longitude).sum() / 3
        }
        let sahara = try await colour(.earth, 23, 10), amazon = try await colour(.earth, -5, -64), australia = try await colour(.earth, -25, 128)
        #expect(sahara.x > 150 && sahara.x > sahara.z + 40)
        #expect(amazon.y > amazon.x && amazon.y > amazon.z && amazon.y < 100)
        #expect(australia.x > australia.z + 40)
        let greenland = try await light(.earth, 74, -40), pacific = try await light(.earth, 0, -150)
        #expect(greenland > 200 && pacific < 40)

        let crisium = try await light(.moon, 17, 59), eastOfIt = try await light(.moon, 17, 80), moscow = try await light(.moon, 27, 148)
        let tycho = try await light(.moon, -43.3, -11.2), farSide = try await light(.moon, 27, 165)
        #expect(crisium < eastOfIt - 30 && moscow < farSide - 25 && tycho > crisium + 70)

        let syrtis = try await colour(.mars, 10, 69), arabia = try await colour(.mars, 20, 30), hellas = try await light(.mars, -42, 72)
        #expect(syrtis.x < arabia.x - 50 && hellas > 170)

        // On 11 December 2025 the Great Red Spot was near 322° west.
        let spot = try await colour(.jupiter, -22.5, 38), mirrored = try await colour(.jupiter, -22.5, -38)
        #expect(spot.x / spot.z > mirrored.x / mirrored.z + 0.3)

        let heart = try await light(.pluto, 25, 178), belton = try await light(.pluto, -3, 125), unseen = try await colour(.pluto, -75, 0)
        #expect(heart > belton + 80)
        #expect(abs(unseen.x - unseen.z) < 3 && unseen.x > 80)
    }

    @Test func fullMapsAreLoadedOnlyWhileABodyIsLarge() async throws {
        let model = try await model(), (renderer, maps) = try renderer(model, maps: true), store = try #require(maps)
        func look(_ zoom: Double) async throws -> Int {
            model.go(to: .mars)
            model.zoom(by: zoom)
            for _ in 0..<2 {
                _ = try renderer.render(model.scene(size: size, now: later), size: size, scale: 2)
                await store.finishLoading()
            }
            return store.memory
        }
        let far = try await look(0.05), near = try await look(1), again = try await look(0.05)
        print("MAPS far \(far / 1_000_000) MB, near \(near / 1_000_000) MB, far again \(again / 1_000_000) MB")
        #expect(far < 20_000_000 && near > 150_000_000 && near < 220_000_000 && again == far)
    }

    @Test func aMissingMapLeavesTheBodyPlain() async throws {
        let context = try MetalContext(shaderSource: String(contentsOf: resources.appending(path: "Shaders/SolarSystem.metal"), encoding: .utf8))
        let store = SurfaceMapStore(context: context) { _ in URL(filePath: "/nowhere.jpg") }
        var failures = 0
        store.failed = { _, _ in failures += 1 }
        let renderer = try SolarSystemRenderer(context: context, stars: [SIMD4(1, 1, 1, 1)], maps: store), model = try await model()
        model.go(to: .mars)
        for _ in 0..<3 {
            let pixels = try renderer.render(model.scene(size: size, now: later), size: size, scale: 1).pixels
            await store.finishLoading()
            #expect(pixels[(350 * 1_000 + 470) * 4 + 2] > 100)
        }
        #expect(failures == 1)
    }

    /// The app is sandboxed, so a link to a file elsewhere would not open.
    @Test func everyMapIsARealFile() throws {
        for map in SolarSystemBody.allCases.compactMap(\.surfaceMap) {
            let values = try resources.appending(path: "Maps/\(map.name).jpg").resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            #expect(values.isRegularFile == true && (values.fileSize ?? 0) > 5_000)
        }
    }

    /// Known sights of the southern and northern sky, against places at the same height on the mirrored side.
    @Test func theMilkyWayIsWhereItIsInTheSky() async throws {
        let context = try MetalContext(shaderSource: String(contentsOf: resources.appending(path: "Shaders/SolarSystem.metal"), encoding: .utf8))
        let renderer = try SolarSystemRenderer(context: context, stars: [SIMD4(1, 1, 1, 1)])
        try await Self.addSpaceTextures(to: renderer, context: context)
        /// Mean light around a place given in degrees, linear and in parts of 1.
        func light(_ ascension: Double, _ declination: Double, shows: Double = 1) throws -> SIMD3<Double> {
            let a = ascension * .pi / 180, d = declination * .pi / 180, forward = SIMD3(cos(d) * cos(a), cos(d) * sin(a), sin(d))
            let right = simd_normalize(simd_cross(forward, SIMD3(0, 0, 1)))
            var scene = SolarSystemScene(toView: simd_double3x3(right, simd_cross(right, forward), forward).transpose, solarRadius: 1)
            scene.milkyWay = shows
            let picture = try renderer.render(scene, size: CGSize(width: 600, height: 600), scale: 1).pixels
            var sum = SIMD3<Double>.zero
            for y in 290..<310 { for x in 290..<310 { for k in 0..<3 {
                let v = Double(picture[(y * 600 + x) * 4 + 2 - k]) / 255
                sum[k] += v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            } } }
            return sum / 400
        }
        let centre = try light(271, -28.5), pole = try light(192.9, 27.1), mirrored = try light(89, -28.5)
        print("SKY centre \(centre) pole \(pole) mirrored \(mirrored)")
        #expect(centre.y > 6 * pole.y && centre.y > 3 * mirrored.y && centre.x > centre.z)
        // The Coalsack beside the bright clouds of Crux, both Magellanic Clouds, and the great dark rift.
        #expect(try light(193, -63).y < 0.6 * light(178, -62).y)
        #expect(try light(80, -69.5).y > 2.5 * light(280, -69.5).y)
        #expect(try light(13, -72.8).y > 2 * light(13, -60).y)
        #expect(try light(271, -28.5, shows: 0) == .zero)
    }

    @Test func aDamagedSkyIsRefused() async throws {
        let context = try MetalContext(shaderSource: String(contentsOf: resources.appending(path: "Shaders/SolarSystem.metal"), encoding: .utf8))
        let whole = try Data(contentsOf: resources.appending(path: "Space/milky-way.astc"), options: .mappedIfSafe)
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).astc")
        defer { try? FileManager.default.removeItem(at: file) }
        for data in [Data(), Data(whole.prefix(10_000)), Data(repeating: 7, count: 4_096)] {
            try data.write(to: file)
            await #expect(throws: CocoaError.self) { _ = try await SpaceTextures.milkyWay(contentsOf: file, device: context.device) }
        }
    }

    /// Gaps with known radii let light through and the ringlets beside them do not. Encke, Huygens and Laplace.
    @Test func gapsInSaturnsRingsAreWhereTheyWereMeasured() throws {
        let source = try #require(CGImageSourceCreateWithURL(resources.appending(path: "Space/saturn-rings.png") as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil)), range = try #require(SolarSystemBody.saturn.ringScan)
        let bytes = try #require(image.dataProvider?.data as Data?)
        func filled(_ radius: Double) -> Double {
            Double(bytes[Int((radius - range.lowerBound) / (range.upperBound - range.lowerBound) * Double(image.width)) * 4 + 3]) / 255
        }
        for gap in [133_584.0, 117_650, 119_930] { #expect(filled(gap) < 0.2, "\(gap) km") }
        for ring in [80_000.0, 95_000, 105_000, 117_300, 125_000, 133_100, 134_000] { #expect(filled(ring) > 0.9, "\(ring) km") }
    }

    /// The air scatters blue light on the day side only.
    @Test func airMakesSunlitOceansBlue() async throws {
        let model = try await model(at: eclipse), (renderer, maps) = try renderer(model, maps: true)
        func middle(day: Bool) async throws -> SIMD3<Int> {
            model.go(to: .earth)
            let sun = SkyCamera.angles(AstronomyEngine.toEcliptic * -(try engine.get().solarSystem(at: engine.get().time(at: eclipse))[.earth].position))
            model.look(longitude: sun.longitude + (day ? 50 : 180), latitude: 0)
            let scene = try model.scene(size: size, now: later)
            _ = try renderer.render(scene, size: size, scale: 1)
            await maps?.finishLoading()
            let pixels = try renderer.render(scene, size: size, scale: 1).pixels, i = (350 * 1_000 + 500) * 4
            return SIMD3(Int(pixels[i + 2]), Int(pixels[i + 1]), Int(pixels[i]))
        }
        let day = try await middle(day: true), night = try await middle(day: false)
        #expect(day.z > day.x + 30 && day.z > 60) // the Indian Ocean
        #expect(night.max() < 40)
    }

    /// Draws real scenes and saves them when COSMOS_SNAPSHOTS names a folder. Also measures one frame.
    @Test func drawsTheRealSolarSystem() async throws {
        let model = try await model(), (renderer, maps) = try renderer(model, maps: true)
        try await Self.addSpaceTextures(to: renderer, context: MetalContext(shaderSource: String(contentsOf: resources.appending(path: "Shaders/SolarSystem.metal"), encoding: .utf8)))
        _ = try model.scene(size: size, now: later)
        let start = ContinuousClock.now
        for _ in 0..<20 { _ = try model.scene(size: size, now: later) }
        let cpu = (ContinuousClock.now - start) / 20
        let gpu = try (0..<8).map { _ in try renderer.render(model.scene(size: size, now: later), size: size, scale: 2).gpuTime }.min()!
        print("FRAME3D scene \(cpu), GPU \(gpu * 1_000) ms")
        #expect(cpu < .milliseconds(8) && gpu < 0.012)
        guard let folder = ProcessInfo.processInfo.environment["COSMOS_SNAPSHOTS"] else { return }
        func save(_ name: String) async throws {
            for _ in 0..<2 { // the small map, then the full one
                _ = try renderer.render(model.scene(size: size, now: later), size: size, scale: 2)
                await maps?.finishLoading()
            }
            let pixels = try renderer.render(model.scene(size: size, now: later), size: size, scale: 2).pixels
            try Data(pixels).write(to: URL(filePath: folder).appending(path: "ss-\(name).bgra"))
        }
        try await save("inner")
        for body in [SolarSystemBody.saturn, .earth] {
            model.select(.body(body))
            let host = NSHostingView(rootView: SolarSystemInspector(model: model).frame(width: 300, height: 900).environment(\.colorScheme, .dark))
            host.frame = NSRect(x: 0, y: 0, width: 300, height: 900)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(300))
            let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: image)
            try image.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "ss-inspector-\(body.rawValue).png"))
        }
        model.select(nil)
        model.show(.whole); try await save("whole")
        model.go(to: .saturn); try await save("saturn")
        model.look(longitude: 85, latitude: -14); try await save("saturn-galaxy") // with the middle of the Milky Way behind it
        model.go(to: .earth); try await save("earth")
        model.zoom(by: 0.06); try await save("moonorbit")
        model.go(to: .sun); try await save("sun")
        model.setDate(eclipse); model.setRate(0); model.go(to: .earth); try await save("eclipse")
        for body in [SolarSystemBody.moon, .mars, .jupiter, .uranus, .neptune, .pluto] { model.go(to: body); try await save(body.rawValue) }
    }
}
