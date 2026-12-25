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
private let greenwich = GeographicLocation(latitude: 51.4779, longitude: -0.0015, elevation: 47)!
private let station = SkyObject.satellite(25_544)

/// Space stations and bright satellites in Live Universe.
@MainActor @Suite struct SkySatelliteTests {
    private func model(at place: GeographicLocation? = greenwich) async throws -> SkyMapModel {
        let model = SkyMapModel(engine: try RealFiles.engine.get(), catalogue: try RealFiles.stars.get(), constellations: try RealFiles.constellations.get(),
                                deepSky: try RealFiles.deepSky.get(), place: place)
        model.timeZone = .gmt
        model.options.remove(.ground)
        model.satellites.set(try SavedOrbits.satellites.get())
        model.setRate(0)
        return model
    }

    /// Passes of the Space Station over Greenwich that can be seen, from 25 December 2026.
    private func passes() async throws -> [SatellitePass] {
        let satellite = try #require(try SavedOrbits.satellites.get().first { $0.elements.catalogueNumber == 25_544 })
        return try PassFinder(engine: RealFiles.engine.get(), place: greenwich, interval: DateInterval(start: satellite.elements.epoch, duration: 6 * 86_400)).passes(of: satellite, onlyVisible: true)
    }

    /// It comes out of Earth's shadow while it is up, as on winter mornings.
    private func leavesShadow(_ pass: SatellitePass) -> Bool { pass.visible!.from.date.timeIntervalSince(pass.rise.date) > 40 }

    @Test func readsSavedOrbitsWithoutInternet() async throws {
        let downloader = Downloader(store: MemoryDownloads(try SavedOrbits.records()), transport: NoInternet(), isAllowed: false)
        let satellites = SkySatellites(engine: try RealFiles.engine.get(), downloader: downloader)
        await satellites.load()
        #expect(satellites.isLoaded && satellites.all.count > 140)
        #expect(satellites.all.prefix(2).map(\.elements.catalogueNumber) == [25_544, 48_274])
        // Docked ships fly at the same place as their station.
        #expect(!satellites.all.contains { $0.elements.name.hasPrefix("PROGRESS") || $0.elements.name.contains("NAUKA") })
        #expect(Set(satellites.all.map(\.elements.catalogueNumber)).count == satellites.all.count)

        try await downloader.forgetEverything()
        await satellites.load()
        #expect(satellites.all.isEmpty && satellites.newest == nil)
    }

    @Test func theNewerOfTwoOrbitsWins() async throws {
        let text = String(decoding: try SavedOrbits.file("stations.csv"), as: UTF8.self).split(whereSeparator: \.isNewline)
        let newer = [String(text[0]), text.first { $0.hasPrefix("ISS (ZARYA)") }!.replacingOccurrences(of: "2026-12-24T17:39", with: "2026-12-26T17:39")].joined(separator: "\n")
        let read = await SkySatellites.read(stations: try SavedOrbits.file("stations.csv"), brightest: Data(newer.utf8))
        let older = try SavedOrbits.satellites.get()[0].elements.epoch
        #expect(read.count == 2 && read[0].elements.epoch.timeIntervalSince(older) == 2 * 86_400)
    }

    /// From NASA's own positions, which JPL Horizons gives, to the point on the screen.
    @Test func theStationIsDrawnWhereNASASaysItIs() async throws {
        let model = try await model(), file = try String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../CosmosOrbitsTests/Fixtures/iss-horizons.csv").standardized, encoding: .utf8)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = "yyyy-MMM-dd HH:mm"
        var checked = 0
        for row in file.split(separator: "\n").filter({ $0.hasPrefix("O,") }).map({ $0.split(separator: ",").map(String.init) }) {
            let azimuth = Double(row[2])!, altitude = Double(row[3])!, distance = Double(row[4])! * 149_597_870.7
            guard altitude > 5 else { continue }
            model.setDate(try #require(formatter.date(from: row[1])))
            model.follow(station)
            let scene = try model.scene(size: size, now: .now + 5)
            let ring = try #require(scene.sprites.last { $0.kind == .ring })
            #expect(hypot(ring.centre.x - 500, ring.centre.y - 350) < 0.5)
            let expected = SkyView(model.shown!.snapshot.frame).refracted(SkyCamera.direction(longitude: -azimuth, latitude: altitude))
            // The prediction itself is up to 8 km off two days later.
            #expect(acos(min(1, simd_dot(expected, scene.camera.direction))) < 8 / distance + 1e-4, "\(row)")
            checked += 1
        }
        #expect(checked > 30)
    }

    @Test func onlyWhatCouldBeSeenIsDrawn() async throws {
        let model = try await model(), pass = try #require(try await passes().first(where: leavesShadow)), visible = pass.visible!
        func stationLabel(_ date: Date) throws -> SkyScene.Label? {
            model.setDate(date)
            model.follow(station)
            _ = try model.scene(size: size, now: .now + 5)
            model.select(nil)
            return try model.scene(size: size, now: .now + 5).labels.first { $0.text == "International Space Station" }
        }
        #expect(try stationLabel(visible.highest.date) != nil)
        #expect(try stationLabel(visible.from.date - 30) == nil) // in Earth's shadow
        model.options.remove(.satellites)
        #expect(try stationLabel(visible.highest.date) == nil)
        model.options.insert(.satellites)
        model.atmosphere = .shared
        #expect(try stationLabel(visible.highest.date) != nil)
        // By day many satellites are up and lit, but hidden by the bright sky.
        let noon = Date(timeIntervalSince1970: 1_798_200_000)
        model.setDate(noon)
        _ = try model.scene(size: size)
        #expect(model.satellites.places(at: noon, from: greenwich).values.filter { $0.now.direction.z > 0 && $0.now.sunlight == .full }.count > 5)
        #expect(model.visibleSatellites(at: noon, starlight: try #require(model.shown?.conditions).starlight).isEmpty)
        // Neither with orbits that are too old, nor when time races.
        model.atmosphere = nil
        #expect(try stationLabel(visible.highest.date + 20 * 86_400) == nil)
        #expect(model.satellites.places(at: visible.highest.date + 20 * 86_400, from: greenwich).isEmpty)
        model.setRate(3_600)
        #expect(model.visibleSatellites(at: visible.highest.date, starlight: 1).isEmpty)
    }

    @Test func clicksAndSearchFindSatellites() async throws {
        let model = try await model(), pass = try #require(try await passes().first)
        model.setDate(pass.visible!.highest.date)
        model.follow(station)
        _ = try model.scene(size: size, now: .now + 5)
        model.select(nil)
        _ = try model.scene(size: size, now: .now + 5)
        #expect(model.object(at: CGPoint(x: 500, y: 350)) == station)
        for text in ["ISS", "space station", "International", "zarya"] { #expect(model.search(text).first == station, "\(text)") }
        #expect(model.search("Hubble Space").first == .satellite(20_580) && model.name(of: .satellite(20_580)) == "Hubble Space Telescope")
        #expect(model.search("Mars").first == .body(.mars) && model.search("Vega").first != nil)
    }

    @Test func detailsAreHonest() async throws {
        let model = try await model(), pass = try #require(try await passes().first(where: leavesShadow)), date = pass.visible!.highest.date
        let info = try model.info(on: station, at: date)
        #expect(info.isUp == true && info.classification == .predictedTrajectory && info.visibility.contains("moving point of light"))
        #expect(info.rows.first { $0.label == "Magnitude" }?.value == "Not in the orbit data")
        let height = try #require(info.facts.first { $0.label == "Above the ground" }?.value.split(separator: " ").first.flatMap { Double($0) })
        #expect((400...440).contains(height))
        #expect(try model.info(on: station, at: pass.visible!.from.date - 30).visibility.contains("shadow"))
        #expect(info.warning == nil)
        #expect(try model.info(on: station, at: date + 7 * 86_400).warning != nil)
        #expect(try model.info(on: station, at: date + 30 * 86_400).visibility.contains("too far"))
        #expect(model.target(of: station) == nil)
        model.place = nil
        #expect(try model.info(on: station, at: date).isUp == nil)
        #expect(try !model.scene(size: size).labels.contains { $0.text.contains("Station") })
    }

    @Test func theNextPassIsTheFirstOneThatCanBeSeen() async throws {
        let engine = try RealFiles.engine.get(), satellite = try SavedOrbits.satellites.get()[0], all = try await passes()
        for index in 0..<3 {
            let start = index == 0 ? satellite.elements.epoch : all[index - 1].visible!.until.date + 60
            let found = try #require(try await SkySatellites.nextVisiblePass(of: satellite, engine: engine, place: greenwich, after: start))
            #expect(abs(found.visible!.from.date.timeIntervalSince(all[index].visible!.from.date)) < 1)
        }
        // Not beyond what the orbit data are good for.
        #expect(try await SkySatellites.nextVisiblePass(of: satellite, engine: engine, place: greenwich, after: satellite.elements.epoch + 11 * 86_400) == nil)

        let model = try await model(), planner = SkyPlanner()
        planner.show(all[0], in: model)
        #expect(model.selection == station && model.isFollowing && abs(model.clock.date(at: .now).timeIntervalSince(all[0].visible!.from.date)) < 2)
    }

    /// Satellites need more pictures than the stars, but not every one the screen could show.
    @Test func theViewDoesNotFollowIntoTheGround() async throws {
        let model = try await model(), pass = try #require(try await passes().first), now = Date.now
        model.setDate(pass.visible!.highest.date)
        model.find(station)
        _ = try model.scene(size: size, now: now)
        _ = try model.scene(size: size, now: now + 5)
        #expect(model.isFollowing && model.camera.direction.z > 0)
        // Half an orbit later it is on the other side of Earth.
        let before = model.camera.direction
        model.setDate(pass.visible!.highest.date + 2_780)
        _ = try model.scene(size: size, now: now + 10)
        _ = try model.scene(size: size, now: now + 15)
        #expect(!model.isFollowing && model.selection == station)
        #expect(simd_distance(model.camera.direction, before) < 1e-6)
    }

    @Test func movesSmoothlyWithoutWaste() async throws {
        let model = try await model(), pass = try #require(try await passes().first)
        model.setDate(pass.visible!.highest.date)
        model.setRate(1)
        model.follow(station)
        _ = try model.scene(size: size, now: .now + 5)
        model.select(nil)
        let start = ContinuousClock.now
        for _ in 0..<20 { _ = try model.scene(size: size) }
        print("SATELLITES scene \((ContinuousClock.now - start) / 20), next picture in \(model.timeUntilNextFrame(size: size))")
        #expect((0.004...0.3).contains(model.timeUntilNextFrame(size: size)))
        model.options.remove(.satellites)
        _ = try model.scene(size: size)
        #expect(model.timeUntilNextFrame(size: size) == 1)
    }
}

/// The panel that says when to look up, or what is missing.
@MainActor @Suite struct SatellitePanelTests {
    @Test(arguments: ["pass", "empty"]) func panelFits(state: String) async throws {
        let coordinator = AppCoordinator(environment: try RealFiles.environment())
        await coordinator.start()
        coordinator.setLocation(.manual(greenwich, .gmt))
        let model = try #require(coordinator.skyMap)
        await model.satellites.load()
        #expect(model.satellites.isLoaded && model.satellites.all.isEmpty)
        if state == "pass" {
            model.satellites.set(try SavedOrbits.satellites.get())
            model.satellites.findNextPass(from: greenwich, now: Date(timeIntervalSince1970: 1_798_200_000))
            for _ in 0..<400 where model.satellites.nextPass == nil { try await Task.sleep(for: .milliseconds(25)) }
            #expect(model.satellites.nextPass?.visible != nil)
        }
        let host = NSHostingView(rootView: SatellitePanel(model: model, planner: SkyPlanner(), coordinator: coordinator).environment(\.colorScheme, .dark))
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        #expect(host.fittingSize.width < 280 && host.fittingSize.height < 190, "\(host.fittingSize)")
        guard let folder = ProcessInfo.processInfo.environment["COSMOS_SNAPSHOTS"] else { return }
        host.appearance = NSAppearance(named: .darkAqua)
        let window = NSWindow(contentRect: host.frame, styleMask: [], backing: .buffered, defer: true)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "satellite-panel-\(state).png"))
    }
}
