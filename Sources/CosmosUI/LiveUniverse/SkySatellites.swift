import CosmosAstronomy
import CosmosCore
import CosmosMissions
import CosmosOrbits
import Foundation
import Observation
import simd

/// The space stations and bright satellites of the sky map, from the orbits that Space Missions has saved. Never uses the internet itself.
@MainActor @Observable
final class SkySatellites {
    /// Days on either side of its orbit data in which a satellite is shown. Low orbits drift away from any prediction.
    nonisolated static let usableDays = 10.0
    /// Days after which the data should be renewed.
    nonisolated static let freshDays = 4.0
    /// Simulated seconds per second. Faster, a satellite would cross the sky within a blink.
    nonisolated static let fastest = 600.0
    /// The magnitude a satellite is drawn with, because the data say nothing about brightness. NASA compares the International Space Station
    /// with "a very bright star" (spotthestation.nasa.gov); all others are drawn alike.
    nonisolated static func drawnMagnitude(_ number: Int) -> Double { number == 25_544 ? -1 : 2 }
    /// Seconds of flight that the streak behind a satellite covers.
    nonisolated static let streak = 8.0

    struct Place {
        var number: Int
        var now: SatelliteSighting
        /// Where it was `streak` seconds ago, as a unit vector on the axes of the horizon.
        var before: SIMD3<Double>
        /// Radians per second across the sky.
        var speed: Double
    }

    /// The stations first, then in the order of the list.
    private(set) var all: [SGP4] = []
    /// The next flight of the International Space Station that can be seen, counted from the real time.
    private(set) var nextPass: SatellitePass?
    private(set) var isLoaded = false

    @ObservationIgnored private let engine: AstronomyEngine
    @ObservationIgnored private let downloader: Downloader?
    @ObservationIgnored private var byNumber: [Int: SGP4] = [:]
    @ObservationIgnored private var fetched: [Date?] = []
    @ObservationIgnored private var station: (place: GeographicLocation, station: GroundStation)?
    @ObservationIgnored private var calculated: (date: Date, place: GeographicLocation, places: [Int: Place])?
    @ObservationIgnored private var path: (number: Int, place: GeographicLocation, track: [(date: Date, sighting: SatelliteSighting)])?
    @ObservationIgnored private var search: Task<Void, Never>?
    @ObservationIgnored private var searchedFor: (place: GeographicLocation, until: Date)?

    init(engine: AstronomyEngine, downloader: Downloader?) {
        self.engine = engine
        self.downloader = downloader
    }

    subscript(number: Int) -> SGP4? { byNumber[number] }

    // MARK: Data

    /// Reads what is saved. Does nothing if that has not changed.
    func load() async {
        guard let downloader else { return }
        let files = [await downloader.stored(SatelliteGroup.stations.request.key), await downloader.stored(SatelliteGroup.brightest.request.key)]
        let dates = files.map(\.fetched)
        if !isLoaded || dates != fetched {
            let read = await Self.read(stations: files[0].body, brightest: files[1].body)
            guard !Task.isCancelled else { return }
            fetched = dates
            set(read)
        }
    }

    func set(_ satellites: [SGP4]) {
        all = satellites
        isLoaded = true
        byNumber = Dictionary(uniqueKeysWithValues: satellites.map { ($0.elements.catalogueNumber, $0) })
        (calculated, path, searchedFor, nextPass) = (nil, nil, nil, nil)
    }

    /// The two stations from the first file and everything in the second. Ships that are docked to a station would only cover it.
    @concurrent static func read(stations: Data?, brightest: Data?) async -> [SGP4] {
        func elements(_ file: Data?) -> [MeanElements] { file.flatMap { try? ElementsFile.read($0).elements } ?? [] }
        var best: [Int: MeanElements] = [:], order: [Int] = []
        for elements in elements(stations).filter({ TrackerModel.stations.contains($0.catalogueNumber) }) + elements(brightest) {
            let number = elements.catalogueNumber
            if best[number] == nil { order.append(number) }
            // The newer data win.
            if best[number].map({ elements.epoch > $0.epoch }) ?? true { best[number] = elements }
        }
        let stations = order.filter(TrackerModel.stations.contains), others = order.filter { !TrackerModel.stations.contains($0) }
        return (stations + others).compactMap { best[$0].flatMap { try? SGP4($0) } }
    }

    /// The time the newest orbit describes.
    var newest: Date? { all.map(\.elements.epoch).max() }

    static func isUsable(_ elements: MeanElements, at date: Date) -> Bool { abs(date.timeIntervalSince(elements.epoch)) <= usableDays * 86_400 }

    // MARK: Positions

    func watch(at date: Date, from place: GeographicLocation) throws -> SkyWatch {
        if station?.place != place { station = (place, GroundStation(place)) }
        return try SkyWatch(engine: engine, station: station!.station, date: date)
    }

    /// Every satellite whose orbit is known well enough at `date`, also those below the horizon.
    func places(at date: Date, from place: GeographicLocation) -> [Int: Place] {
        if let calculated, calculated.date == date, calculated.place == place { return calculated.places }
        guard !all.isEmpty, let now = try? watch(at: date, from: place), let earlier = try? watch(at: date - Self.streak, from: place) else { return [:] }
        var result: [Int: Place] = [:]
        for satellite in all where Self.isUsable(satellite.elements, at: date) {
            guard let here = now.sighting(of: satellite), let before = earlier.sighting(of: satellite) else { continue }
            let number = satellite.elements.catalogueNumber
            result[number] = Place(number: number, now: here, before: before.direction, speed: simd_distance(here.direction, before.direction) / Self.streak)
        }
        calculated = (date, place, result)
        return result
    }

    /// The whole flight across the sky that is under way at `date`. Kept while it lasts.
    func track(of number: Int, at date: Date, from place: GeographicLocation) -> [(date: Date, sighting: SatelliteSighting)] {
        if let path, path.number == number, path.place == place, let first = path.track.first, let last = path.track.last, first.date <= date, date <= last.date { return path.track }
        // On full ten seconds, so that full minutes are among them.
        let start = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 10).rounded(.down) * 10)
        guard let satellite = byNumber[number], Self.isUsable(satellite.elements, at: date), let watch = try? watch(at: start, from: place) else { return [] }
        let track = watch.track(of: satellite, engine: engine, step: 10, limit: 1_800)
        path = (number, place, track)
        return track
    }

    // MARK: Passes

    /// Looks for the next flight of the Space Station, unless the last answer still holds.
    func findNextPass(from place: GeographicLocation?, now: Date = .now) {
        guard let place, let satellite = byNumber[25_544] else {
            (nextPass, searchedFor) = (nil, nil)
            return
        }
        if let searchedFor, searchedFor.place == place, now < searchedFor.until { return }
        // Asked again when this pass is over, or tomorrow if there is none.
        searchedFor = (place, now + 86_400)
        search?.cancel()
        search = Task {
            let found = try? await Self.nextVisiblePass(of: satellite, engine: engine, place: place, after: now)
            guard !Task.isCancelled else { return }
            nextPass = found
            if let end = found?.visible?.until.date { searchedFor = (place, end) }
        }
    }

    /// The first flight that can be seen while the orbit data are good enough. Nil if there is none.
    @concurrent static func nextVisiblePass(of satellite: SGP4, engine: AstronomyEngine, place: GeographicLocation, after start: Date) async throws -> SatellitePass? {
        let last = satellite.elements.epoch + usableDays * 86_400
        var from = max(start, satellite.elements.epoch - usableDays * 86_400)
        while from < last {
            try Task.checkCancellation()
            let end = min(last, from + 86_400)
            // Reaches into the next day, so that a pass over midnight stays in one piece.
            let passes = try PassFinder(engine: engine, place: place, interval: DateInterval(start: from, end: end + 1_800)).passes(of: satellite, onlyVisible: true)
            if let first = passes.first(where: { $0.visible!.until.date > start + 5 && $0.visible!.until.date.timeIntervalSince($0.visible!.from.date) > 20 }) { return first }
            from = end
        }
        return nil
    }
}

extension MeanElements {
    /// What it is, as far as its name tells.
    var kind: String {
        if TrackerModel.stations.contains(catalogueNumber) { return "Space station" }
        if catalogueNumber == 20_580 { return "Space telescope" }
        return name.contains("R/B") ? "Used rocket stage in orbit" : "Satellite"
    }
}
