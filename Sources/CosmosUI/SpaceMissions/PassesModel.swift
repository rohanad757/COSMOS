import CosmosAstronomy
import CosmosCore
import CosmosOrbits
import Foundation
import Observation

/// When satellites cross the user's sky. Everything is worked out on this Mac; the location is never sent anywhere.
@MainActor @Observable final class PassesModel {
    enum Subject: String, CaseIterable, Identifiable {
        case stations = "Space Stations", brightest = "Bright Satellites", selection = "Selected Satellite"
        var id: Self { self }
        var days: Int { self == .brightest ? 1 : 10 }
    }

    /// The sky around one pass, for the chart.
    struct Chart: Sendable {
        struct Star: Sendable { var direction: HorizontalCoordinates, magnitude: Double }
        struct Planet: Sendable { var name: String, direction: HorizontalCoordinates }
        var stars: [Star], planets: [Planet]
        var track: [SatellitePass.Moment]
    }

    var subject = Subject.stations
    /// Also passes by day or in Earth's shadow.
    var showsAll = false
    private(set) var passes: [SatellitePass] = []
    private(set) var isSearching = false
    private(set) var problem: String?
    var open: SatellitePass.ID?

    let engine: AstronomyEngine
    let catalogue: StarCatalogue

    init(engine: AstronomyEngine, catalogue: StarCatalogue) {
        self.engine = engine
        self.catalogue = catalogue
    }

    /// Runs until done or cancelled.
    func search(among satellites: [SGP4], from place: GeographicLocation, now: Date = .now) async {
        isSearching = true
        defer { isSearching = false }
        let interval = DateInterval(start: now, duration: Double(subject.days) * 86_400)
        do {
            // A satellite just above the haze is hard to find, and there are plenty of higher ones.
            let found = try await Self.find(satellites, engine: engine, place: place, interval: interval, showsAll: showsAll, lowest: subject == .brightest ? 30 : 0)
            guard !Task.isCancelled else { return }
            passes = found
            problem = nil
            if !found.contains(where: { $0.id == open }) { open = nil }
        } catch is CancellationError {
        } catch {
            problem = "Passes could not be calculated. \(error)"
        }
    }

    @concurrent private static func find(_ satellites: [SGP4], engine: AstronomyEngine, place: GeographicLocation, interval: DateInterval, showsAll: Bool,
                                         lowest: Double) async throws -> [SatellitePass] {
        let finder = try PassFinder(engine: engine, place: place, interval: interval)
        return try await withThrowingTaskGroup(of: [SatellitePass].self) { group in
            for satellite in satellites {
                group.addTask {
                    try Task.checkCancellation()
                    return finder.passes(of: satellite, onlyVisible: !showsAll).filter { ($0.visible?.highest ?? $0.highest).direction.altitude >= lowest }
                }
            }
            return try await group.reduce(into: []) { $0 += $1 }.sorted { ($0.visible?.from ?? $0.rise).date < ($1.visible?.from ?? $1.rise).date }
        }
    }

    func chart(for pass: SatellitePass, from place: GeographicLocation) async -> Chart? {
        await Self.chart(pass, engine: engine, stars: catalogue.stars.prefix(500).filter { $0.magnitude < 4 }, place: place)
    }

    @concurrent private static func chart(_ pass: SatellitePass, engine: AstronomyEngine, stars: [CatalogueStar], place: GeographicLocation) async -> Chart? {
        let time = engine.time(at: pass.visible?.highest.date ?? pass.highest.date)
        guard let finder = try? PassFinder(engine: engine, place: place, interval: DateInterval(start: pass.rise.date, end: pass.set.date)),
              let positions = try? engine.positions(of: stars, at: time, from: place),
              let bodies = try? engine.positions(of: [.sun, .moon, .mercury, .venus, .mars, .jupiter, .saturn], at: time, from: place) else { return nil }
        return Chart(stars: positions.compactMap { star in star.horizontal.flatMap { $0.altitude > 0 ? .init(direction: $0, magnitude: star.star.magnitude) : nil } },
                     planets: bodies.compactMap { body in body.horizontal.flatMap { $0.altitude > 0 ? .init(name: body.body.name, direction: $0) : nil } },
                     track: finder.track(of: pass))
    }
}
