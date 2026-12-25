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

private let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let resources = root.appending(path: "Resources")
private func fixture(_ name: String) throws -> Data { try Data(contentsOf: root.appending(path: "Tests/CosmosMissionsTests/Fixtures/\(name)")) }
private let engine = Result {
    AstronomyEngine(kernel: try SPKKernel(contentsOf: resources.appending(path: "Ephemeris/de440s.bsp")),
                    earthOrientation: try EarthOrientationTable(contentsOf: resources.appending(path: "EarthOrientation/finals2000A.all")))
}
private let catalogue = Result { try StarCatalogue(contentsOf: resources.appending(path: "Stars/hipparcos.stars")) }
private let satellites = Result {
    var seen: Set<Int> = []
    return try (ElementsFile.read(fixture("stations.csv")).elements + ElementsFile.read(fixture("visual.csv")).elements)
        .filter { seen.insert($0.catalogueNumber).inserted }.compactMap { try? SGP4($0) }
}
private let size = CGSize(width: 1_000, height: 700)
private let noon = Date(timeIntervalSince1970: 1_798_200_000) // 25 December 2026
private let greenwich = GeographicLocation(latitude: 51.4779, longitude: -0.0015, elevation: 46)!

@MainActor private func snapshot(_ name: String, _ view: some View, width: Double) throws -> CGSize {
    let host = NSHostingView(rootView: view.frame(width: width).background(Theme.background).environment(\.colorScheme, .dark))
    host.appearance = NSAppearance(named: .darkAqua)
    host.frame = CGRect(origin: .zero, size: CGSize(width: width, height: min(1_400, max(200, host.fittingSize.height))))
    let window = NSWindow(contentRect: host.frame, styleMask: [], backing: .buffered, defer: true)
    window.appearance = host.appearance
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    if let folder = ProcessInfo.processInfo.environment["COSMOS_SNAPSHOTS"] {
        try bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "missions-\(name).png"))
    }
    return host.fittingSize
}

@MainActor @Suite struct TrackerTests {
    private func tracker() throws -> TrackerModel {
        let tracker = TrackerModel(engine: try engine.get())
        tracker.setSatellites(try satellites.get())
        tracker.setDate(noon)
        tracker.setRate(0)
        return tracker
    }

    /// Long enough for any camera movement to end.
    private var later: Date { .now + 10 }

    @Test func followingPutsTheStationWhereItReallyIs() throws {
        let tracker = try tracker()
        tracker.select(25_544)
        tracker.setViewpoint(.follow)
        let scene = try tracker.scene(size: size, now: later)
        let point = try #require(scene.selection?.centre)
        #expect(tracker.satellite(at: point) == 25_544)
        // The drawn place is the one that the pass predictions use, from which NASA's trajectory differs by at most 6 km.
        let engine = try engine.get(), frame = try engine.earthFrame(at: engine.time(at: noon)), state = try #require(tracker.swarm[25_544]).state(at: noon)
        let earth = try #require(scene.bodies.first { $0.surface?.hasBlueAir == true })
        let onICRS = frame.toFixed.transpose * (frame.fromTEME * state.position)
        let expected = try #require(OrbitCamera.project(scene.toView * (earth.centre + onICRS), in: size))
        #expect(hypot(expected.x - point.x, expected.y - point.y) < 0.01)
        // The map of Earth under it is turned the same way.
        #expect(simd_distance(earth.toFixed * onICRS, frame.fromTEME * state.position) < 0.01)
        #expect(scene.paths.count == 3 && scene.labels.first?.text == "International Space Station")
    }

    @Test func linesPassThroughAndBelowTheSatellite() throws {
        let tracker = try tracker()
        tracker.select(25_544)
        let scene = try tracker.scene(size: size, now: later), earth = try #require(scene.bodies.first { $0.surface?.hasBlueAir == true })
        let engine = try engine.get(), frame = try engine.earthFrame(at: engine.time(at: noon)), state = try #require(tracker.swarm[25_544]).state(at: noon)
        let place = earth.centre + frame.toFixed.transpose * frame.fromTEME * state.position
        func nearest(_ path: SolarSystemScene.Path, _ goal: SIMD3<Double>) -> Double { path.points.map { simd_distance(SIMD3(Double($0.x), Double($0.y), Double($0.z)), goal) }.min()! }
        #expect(nearest(scene.paths[0], place) < 0.1)
        let ground = GroundPoint(below: frame.fromTEME * state.position)
        let below = earth.centre + frame.toFixed.transpose * GroundStation(GeographicLocation(latitude: ground.latitude, longitude: ground.longitude, elevation: 6_000)!).position
        #expect(nearest(scene.paths[1], below) < 0.1)
        // One revolution later the track passes where the satellite then really is.
        let period = tracker.swarm[25_544]!.elements.period * 60, then = noon + period, turned = AstronomyEngine.fromTEME(at: engine.time(at: then)) * (try tracker.swarm[25_544]!.state(at: then).position)
        let point = GroundPoint(below: turned), goal = earth.centre + frame.toFixed.transpose * GroundStation(GeographicLocation(latitude: point.latitude, longitude: point.longitude, elevation: 6_000)!).position
        #expect(nearest(scene.paths[1], goal) < 0.5)
    }

    @Test func onTheGreenCircleTheSatelliteIsAtTheHorizon() throws {
        let engine = try engine.get()
        for satellite in try satellites.get().prefix(60) {
            let fixed = AstronomyEngine.fromTEME(at: engine.time(at: noon)) * (try satellite.state(at: noon).position)
            for point in TrackerModel.horizon(below: fixed).enumerated().filter({ $0.offset % 20 == 0 }).map(\.element) {
                let ground = GroundPoint(below: SIMD3(point.x, point.y, point.z))
                let look = GroundStation(GeographicLocation(latitude: ground.latitude, longitude: ground.longitude)!).look(at: fixed)
                #expect(abs(look.direction.altitude) < 0.35, "\(satellite.elements.name)") // Earth is not quite a ball
            }
        }
    }

    @Test func theViewFromASatelliteLooksAheadAndDown() throws {
        let place = SIMD3(6_800.0, 0, 0), velocity = SIMD3(0.0, 7.5, 0)
        let level = TrackerModel.onboard(place: place, velocity: velocity, gaze: .zero).toView
        #expect(simd_distance(level * SIMD3(0, 1, 0), SIMD3(0, 0, 1)) < 1e-12 && simd_distance(level * SIMD3(1, 0, 0), SIMD3(0, 1, 0)) < 1e-12)
        // Flying east on the equator, south is on the right.
        #expect(simd_distance(level * SIMD3(0, 0, -1), SIMD3(1, 0, 0)) < 1e-12)
        let down = TrackerModel.onboard(place: place, velocity: velocity, gaze: SIMD2(40, -90)).toView
        #expect(simd_distance(down * SIMD3(-1, 0, 0), SIMD3(0, 0, 1)) < 1e-12 && abs(down.determinant - 1) < 1e-12 || abs(down.determinant + 1) < 1e-12)
        #expect(TrackerModel.isBehindEarth(SIMD3(-7_000, 0, 0), from: SIMD3(20_000, 0, 0)) && !TrackerModel.isBehindEarth(SIMD3(7_000, 0, 0), from: SIMD3(20_000, 0, 0)))
    }

    @Test func shortStepsBetweenCalculationsAreExact() throws {
        let swarm = SatelliteSwarm()
        swarm.set(try satellites.get(), emphasised: [])
        let first = swarm.states(at: noon), second = swarm.states(at: noon + SatelliteSwarm.reach)
        #expect(first.version == second.version && second.age == SatelliteSwarm.reach && swarm.states(at: noon + 11).version != first.version)
        for (index, satellite) in swarm.satellites.enumerated() {
            guard let place = SatelliteSwarm.place(index, in: second.states, age: second.age), let truth = try? satellite.state(at: noon + second.age).position else { continue }
            #expect(simd_distance(place, truth) < 0.1)
        }
        // Far from the date of the orbit data nothing is shown rather than something wrong.
        _ = swarm.states(at: noon + 60 * 86_400)
        #expect(swarm.hidden == swarm.satellites.count)
    }

    @Test func thousandsOfSatellitesAreFastEnough() throws {
        let some = try satellites.get(), swarm = SatelliteSwarm()
        swarm.set((0..<100).flatMap { _ in some }, emphasised: [])
        let clock = ContinuousClock(), start = clock.now
        for step in 0..<10 { _ = swarm.states(at: noon + Double(step) * 60) }
        let each = (clock.now - start) / 10
        print("\(swarm.satellites.count) satellites in \(each)")
        #expect(each < .milliseconds(250)) // generous, for unoptimised test builds on a busy Mac
    }

    @Test func searchFindsStationsFirst() throws {
        let tracker = try tracker()
        #expect(tracker.search("space sta").first?.catalogueNumber == 25_544 && tracker.search("25544").count == 1)
        #expect(tracker.search("hubble").first?.catalogueNumber == 20_580 && tracker.search(" ").isEmpty)
    }

    @Test func aNextVisiblePassIsFound() async throws {
        let tracker = try tracker()
        tracker.place = greenwich
        tracker.select(25_544)
        #expect(tracker.isSearchingPass)
        await tracker.finishSearching()
        #expect(!tracker.isSearchingPass)
        tracker.select(nil)
        #expect(tracker.nextPass == nil)
    }

    /// The GPU draws each satellite where the CPU says it is, and none that Earth hides.
    @Test func picturesShowTheSatellites() async throws {
        let context = try MetalContext(shaderSource: ShaderSource.solarSystem.text(in: resources.appending(path: "Shaders")))
        let stars = try catalogue.get().stars, maps = SurfaceMapStore(context: context) { resources.appending(path: "Maps/\($0).jpg") }
        let renderer = try SolarSystemRenderer(context: context, stars: GalaxyDrawing.appearance(of: stars), maps: maps)
        renderer.setDirections(try engine.get().directions(ofStarsAround: stars, at: engine.get().time(at: noon)))
        try await SolarSystemTests.addSpaceTextures(to: renderer, context: context)
        let folder = ProcessInfo.processInfo.environment["COSMOS_SNAPSHOTS"].map { URL(filePath: $0) }
        func picture(_ name: String, _ scene: SolarSystemScene) async throws -> [UInt8] {
            for _ in 0..<2 { _ = try renderer.render(scene, size: size, scale: 2); await maps.finishLoading() }
            let picture = try renderer.render(scene, size: size, scale: 2)
            try folder.map { try Data(picture.pixels).write(to: $0.appending(path: "ss-\(name).bgra")) }
            return picture.pixels
        }
        let tracker = try tracker()
        tracker.place = greenwich
        var scene = try tracker.scene(size: size, now: later)
        let with = try await picture("tracker-globe", scene), swarm = try #require(scene.satellites)
        scene.satellites = nil
        let without = try renderer.render(scene, size: size, scale: 2).pixels
        var seen = 0
        for index in tracker.swarm.satellites.indices {
            guard let place = SatelliteSwarm.place(index, in: swarm.states, age: swarm.age) else { continue }
            let there = swarm.toSky * place
            guard let point = OrbitCamera.project(scene.toView * (there + swarm.centre), in: size), CGRect(x: 5, y: 5, width: 990, height: 690).contains(point) else { continue }
            let pixel = (Int(point.y * 2) * 2_000 + Int(point.x * 2)) * 4, hasChanged = (0..<3).contains { with[pixel + $0] != without[pixel + $0] }
            // Close to the edge of the disc Earth's flattening decides, which only the GPU takes into account.
            let eye = -swarm.centre, way = simd_normalize(there - eye), miss = simd_length(eye - simd_dot(eye, way) * way)
            if TrackerModel.isBehindEarth(there, from: eye) || abs(miss - 6_367) < 15 { continue }
            seen += 1
            #expect(hasChanged, "\(tracker.swarm.satellites[index].elements.name)")
        }
        #expect(seen > 40)
        tracker.select(25_544)
        tracker.setViewpoint(.follow)
        _ = try await picture("tracker-follow", tracker.scene(size: size, now: later))
        tracker.setViewpoint(.onboard)
        _ = try await picture("tracker-onboard", tracker.scene(size: size, now: later))
    }
}

@MainActor @Suite struct PassesTests {
    @Test func passesAreListedInOrderWithAChart() async throws {
        let model = PassesModel(engine: try engine.get(), catalogue: try catalogue.get())
        let stations = try satellites.get().filter { TrackerModel.stations.contains($0.elements.catalogueNumber) }
        model.showsAll = true
        await model.search(among: stations, from: greenwich, now: noon)
        // Tiangong turns back at 41.5° north, so from here it stays low.
        let tiangong = model.passes.filter { $0.elements.catalogueNumber == 48_274 }
        #expect(model.passes.count - tiangong.count > 20 && tiangong.allSatisfy { $0.highest.direction.altitude < 20 && (90...270).contains($0.highest.direction.azimuth) })
        #expect(model.passes == model.passes.sorted { ($0.visible?.from ?? $0.rise).date < ($1.visible?.from ?? $1.rise).date })
        let all = model.passes.count
        model.showsAll = false
        await model.search(among: stations, from: greenwich, now: noon)
        #expect(model.passes.count < all && model.passes.allSatisfy { $0.visible != nil })
        model.subject = .brightest
        await model.search(among: try satellites.get(), from: greenwich, now: noon)
        let pass = try #require(model.passes.first { $0.visible!.highest.direction.altitude > 50 })
        #expect(model.passes.allSatisfy { $0.visible!.highest.direction.altitude >= 30 })
        let chart = try #require(await model.chart(for: pass, from: greenwich))
        #expect(chart.track.count == 61 && chart.stars.count > 30)
        #expect(try snapshot("chart", SkyChart(pass: pass, chart: chart, zone: .gmt).frame(width: 300, height: 300), width: 300).height == 300)
    }

    @Test func theChartIsHeldOverhead() {
        let size = CGSize(width: 232, height: 232)
        func place(_ azimuth: Double, _ altitude: Double) -> CGPoint { SkyChart.point(HorizontalCoordinates(direction: SIMD3(cos(altitude * .pi / 180) * cos(azimuth * .pi / 180), -cos(altitude * .pi / 180) * sin(azimuth * .pi / 180), sin(altitude * .pi / 180))), in: size) }
        #expect(abs(place(0, 0).y - 16) < 1e-9 && abs(place(90, 0).x - 16) < 1e-9 && abs(place(180, 45).y - 166) < 1e-9 && abs(place(20, 90).x - 116) < 1e-9)
    }
}

@MainActor @Suite struct ProbeTests {
    @Test func aProbeIsShownAtJPLsPosition() async throws {
        let model = ProbesModel(engine: try engine.get()), voyager = try #require(Probe.all.first { $0.name == "Voyager 1" })
        await model.setTrajectory(try Trajectory(fixture("voyager.txt")), for: voyager)
        model.setDate(noon)
        model.setRate(0)
        model.showAll()
        let scene = try model.scene(size: size, now: .now + 10)
        let state = try #require(model.state(of: voyager.id, at: noon)), sun = try #require(scene.bodies.first)
        let drawn = try #require(scene.bodies.first { $0.radius == 0.01 })
        #expect(simd_distance(drawn.centre - sun.centre, state.position) < 1)
        #expect(simd_length(state.position) / 149_597_870.7 > 165 && simd_length(state.position) / 149_597_870.7 < 175)
        let point = try #require(OrbitCamera.project(scene.toView * drawn.centre, in: size))
        model.click(at: point, twice: false)
        #expect(model.selection == voyager.id)
        model.go(to: voyager.id)
        let near = try model.scene(size: size, now: .now + 10), middle = try #require(near.selection?.centre)
        #expect(hypot(middle.x - 500, middle.y - 350) < 0.01)
        let rows = ProbeDetails.rows(voyager, probes: model, at: noon)
        #expect(rows.contains { $0.label == "Speed seen from Sun" && $0.value.hasPrefix("16.") } && rows.contains { $0.label == "Light and radio take" && ($0.value.hasPrefix("23") || $0.value.hasPrefix("24")) }, "\(rows)")
        #expect(ProbeDetails.rows(voyager, probes: model, at: noon + 40 * 86_400).first?.value == "No path for this date")
    }

    /// Drawn lines keep to the curve that the spacecraft follows, and end where JPL's table does.
    @Test func drawnPathsAreSmooth() throws {
        let path = try Trajectory(fixture("voyager.txt")), times = path.drawingTimes()
        #expect(times.first == path.times.first && times.last == path.times.last && times == times.sorted() && times.count >= path.times.count)
        #expect(Set(path.times).isSubset(of: Set(times)))
    }

    @Test func passesInWords() {
        #expect(PassText.compass(359) == "north" && PassText.compass(22) == "north" && PassText.compass(23) == "northeast" && PassText.compass(180) == "south")
    }

    @Test func milestonesAreInOrder() {
        for probe in Probe.all {
            let days = probe.milestones.map { $0.year * 10_000 + $0.month * 100 + $0.day }
            #expect(days == days.sorted() && probe.milestones.first?.text == "Launch" && probe.website.scheme == "https", "\(probe.name)")
        }
        #expect(Set(Probe.all.map(\.id)).count == Probe.all.count)
    }
}

@MainActor @Suite struct MissionsModelTests {
    private func model(usesInternet: Bool = false) throws -> MissionsModel {
        func record(_ request: DownloadRequest, _ file: String, age: Double) throws -> DownloadRecord {
            DownloadRecord(key: request.key, body: try fixture(file), fetched: .now - age, notBefore: .now - 60)
        }
        let store = MemoryDownloads(try [record(SatelliteGroup.stations.request, "stations.csv", age: 20_000), record(SatelliteGroup.brightest.request, "visual.csv", age: 400_000),
                                         record(LaunchSchedule.request, "launches.json", age: 90_000), record(SpaceCrew.request, "crew.json", age: 90_000),
                                         record(DeepSpaceNetworkStatus.request, "dsn.xml", age: 86_400)])
        return MissionsModel(engine: try engine.get(), catalogue: try catalogue.get(), downloader: Downloader(store: store, transport: NoInternet(), isAllowed: usesInternet))
    }

    private func open(_ page: MissionsModel.Page, _ model: MissionsModel, usesInternet: Bool = false, until isReady: () -> Bool) async throws {
        model.page = page
        let task = Task { await model.keepFresh(page, usesInternet: usesInternet) }
        for _ in 0..<200 where !isReady() { try await Task.sleep(for: .milliseconds(20)) }
        task.cancel()
        #expect(isReady())
    }

    /// The acceptance test for a missing connection: old data are shown, with their age and the reason.
    @Test(arguments: [false, true]) func withoutInternetStoredDataAreShownWithTheirAge(usesInternet: Bool) async throws {
        let model = try model(usesInternet: usesInternet)
        try await open(.satellites, model, usesInternet: usesInternet) { model.tracker.satellites.count > 150 && !model.orbitStatus.isLoading && model.orbitStatus.problem != nil }
        #expect(model.tracker.swarm[25_544] != nil && abs(model.orbitStatus.fetched!.timeIntervalSinceNow + 400_000) < 300)
        try await open(.launches, model, usesInternet: usesInternet) { model.launches.count == 5 && model.launchStatus.problem != nil }
        try await open(.people, model, usesInternet: usesInternet) { model.crew.count == 10 }
        try await open(.deepSpace, model, usesInternet: usesInternet) { model.networkStatus.fetched != nil }
        // A day-old antenna status must not look like now.
        #expect(model.network == nil)
        try await model.deleteDownloads()
        #expect(model.launches.isEmpty && model.tracker.satellites.isEmpty && model.orbitStatus.fetched == nil)
    }

    @Test func pagesFit() async throws {
        let model = try model()
        let coordinator = AppCoordinator(environment: .live())
        try await open(.launches, model) { model.launches.count == 5 }
        try await open(.people, model) { !model.crew.isEmpty }
        try await open(.satellites, model) { model.tracker.satellites.count > 150 }
        for (name, view) in [("launches", AnyView(LaunchesView(model: model, coordinator: coordinator).frame(height: 700))), ("people", AnyView(CrewView(model: model, coordinator: coordinator).frame(height: 700)))] {
            #expect(try snapshot(name, view, width: 620).width <= 620)
        }
        model.tracker.setDate(noon)
        model.tracker.setRate(0)
        model.tracker.select(25_544)
        #expect(try snapshot("satellite", SatelliteDetails(model: model, tracker: model.tracker, coordinator: coordinator).font(.callout).padding(14), width: 260).width <= 260)
        model.probes.select(-31)
        await model.probes.setTrajectory(try Trajectory(fixture("voyager.txt")), for: Probe.all[0])
        #expect(try snapshot("probe", ProbeDetails(model: model, probes: model.probes).font(.callout).padding(14), width: 260).width <= 260)
        #expect(try snapshot("internet", InternetPanel(coordinator: coordinator), width: 600).width <= 600)
    }

    @Test func launchTimesAreNoMoreExactThanTheirSource() throws {
        let launches = try LaunchSchedule.read(fixture("launches.json")), zone = TimeZone(identifier: "Pacific/Auckland")!
        let month = try #require(launches.first { $0.precision == .month }), quarter = try #require(launches.first { $0.precision == .vague("Quarter 1") })
        #expect(MissionText.time(of: month, in: zone).contains("December") && !MissionText.time(of: month, in: zone).contains(":"))
        #expect(MissionText.time(of: quarter, in: zone) == "Quarter 1, 2027")
        let exact = try #require(launches.first { $0.precision == .minute })
        #expect(MissionText.countdown(to: exact, now: exact.time - 90_061) == "T−1 d 01:01:01" && MissionText.countdown(to: exact, now: exact.time + 1) == nil && MissionText.countdown(to: month, now: noon) == nil)
    }
}
