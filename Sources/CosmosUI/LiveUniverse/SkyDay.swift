import CosmosAstronomy
import CosmosCore
import CosmosOrbits
import Foundation
import Observation
import simd

/// One night with the halves of the days around it: from noon to noon.
struct SkyDay: Sendable, Equatable {
    enum Light: Int, Sendable { case day, civil, nautical, astronomical, night }

    let interval: DateInterval
    let place: GeographicLocation
    let sun: SkyTrack
    let moon: SkyTrack
    /// When the light changes, with what comes after.
    let changes: [(date: Date, light: Light)]

    static func == (a: Self, b: Self) -> Bool { a.interval == b.interval && a.place == b.place }

    /// Sun altitudes at which each kind of light begins. Twilight ends when the Sun is 18° down.
    static func light(sunAltitude: Double) -> Light {
        switch sunAltitude {
        case (-50.0 / 60)...: .day
        case (-6.0)...: .civil
        case (-12.0)...: .nautical
        case (-18.0)...: .astronomical
        default: .night
        }
    }

    /// The noon before `date`, on the clocks of `zone`, to the next one.
    static func interval(around date: Date, in zone: TimeZone) -> DateInterval {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let morning = calendar.startOfDay(for: date.addingTimeInterval(-43_200)), noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: morning) ?? morning.addingTimeInterval(43_200)
        let start = noon > date ? noon.addingTimeInterval(-86_400) : noon
        return DateInterval(start: start, end: max(date.addingTimeInterval(1), calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)))
    }

    init(_ engine: AstronomyEngine, interval: DateInterval, from place: GeographicLocation) throws {
        self.interval = interval
        self.place = place
        sun = try engine.track(of: .body(.sun), during: interval, from: place)
        moon = try engine.track(of: .body(.moon), during: interval, from: place)
        var changes: [(Date, Light)] = [(interval.start, Self.light(sunAltitude: sun.points[0].altitude))]
        for (altitude, above, below) in [(-50.0 / 60, Light.day, Light.civil), (-6, .civil, .nautical), (-12, .nautical, .astronomical), (-18, .astronomical, .night)] {
            changes += try engine.crossings(of: altitude, points: sun.points, target: .body(.sun), from: place).map { ($0.date, $0.isRising ? above : below) }
        }
        self.changes = changes.sorted { $0.0 < $1.0 }
    }

    var light: [(range: Range<Date>, light: Light)] {
        zip(changes, changes.dropFirst().map(\.date) + [interval.end]).compactMap { $0.date < $1 ? ($0.date..<$1, $0.light) : nil }
    }

    /// The time without any sunlight in the sky, or the darkest there is.
    var darkness: Range<Date>? { light.filter { $0.light == .night }.max { $0.range.lowerBound.distance(to: $0.range.upperBound) < $1.range.lowerBound.distance(to: $1.range.upperBound) }?.range }

    func share(_ date: Date) -> Double { min(1, max(0, date.timeIntervalSince(interval.start) / interval.duration)) }
}

/// Keeps the night around the shown time and the path of the selected object through it, calculated in the background.
@MainActor @Observable
final class SkyPlanner {
    private(set) var day: SkyDay?
    private(set) var track: SkyTrack?
    /// What went wrong or could not be found, for the object card.
    private(set) var message: String?
    private(set) var isSearching = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var wanted: Wanted?

    private struct Wanted: Equatable { let interval: DateInterval, place: GeographicLocation, target: SkyTarget?, object: SkyObject? }

    func update(_ model: SkyMapModel, zone: TimeZone, at date: Date) {
        guard let place = model.place else {
            (day, track, wanted) = (nil, nil, nil)
            return
        }
        let object = model.selection, isNew = object != wanted?.object
        // A star's direction hardly changes, so it is only looked up when something else does.
        let target = isNew || wanted?.target == nil ? model.target(of: object) : wanted?.target
        let next = Wanted(interval: SkyDay.interval(around: date, in: zone), place: place, target: target, object: object)
        guard next != wanted else { return }
        if isNew { (track, message) = (nil, nil) }
        wanted = next
        task?.cancel()
        let old = day
        task = Task { [engine = model.engine] in
            do {
                let result = try await Self.calculate(engine, next, old)
                guard !Task.isCancelled else { return }
                (day, track) = result
            } catch { if !Task.isCancelled { message = "The times for this night could not be calculated. \(error)" } }
        }
    }

    @concurrent private static func calculate(_ engine: AstronomyEngine, _ wanted: Wanted, _ old: SkyDay?) async throws -> (SkyDay, SkyTrack?) {
        let day = if let old, old.interval == wanted.interval, old.place == wanted.place { old } else { try SkyDay(engine, interval: wanted.interval, from: wanted.place) }
        return (day, try wanted.target.map { try engine.track(of: $0, during: wanted.interval, from: wanted.place) })
    }

    // MARK: Finding a time

    /// Goes to the next time without daylight: now, if it is dark, or when tonight's twilight has faded.
    func showTonight(_ model: SkyMapModel, zone: TimeZone) {
        find(model) { engine, place in
            if try engine.altitude(of: .body(.sun), at: .now, from: place) < -14 { return .now }
            let day = DateInterval(start: .now, duration: 86_400), sun = try engine.track(of: .body(.sun), during: day, from: place)
            if let evening = try engine.crossings(of: -14, points: sun.points, target: .body(.sun), from: place).first(where: { !$0.isRising }) { return evening.date }
            return sun.points.min { $0.altitude < $1.altitude }?.date // in summer far from the equator it never gets dark
        }
    }

    /// Goes to the next time when the selected object stands well above the horizon in a dark sky.
    func showWhenUp(_ model: SkyMapModel) {
        guard let object = model.selection, let target = model.target(of: object) else { return }
        let start = model.clock.date(at: .now), isSun = object == .body(.sun)
        find(model, orSay: "It does not stand above the horizon in a dark sky within a year from here.") { engine, place in
            for day in [0, 1, 2, 3, 4, 5, 6, 8, 10, 13, 16, 20, 25] + Array(stride(from: 30, through: 366, by: 10)) {
                try Task.checkCancellation()
                let track = try engine.track(of: target, during: DateInterval(start: start.addingTimeInterval(Double(day) * 86_400), duration: 86_400), from: place, samples: 49)
                let good = try track.points.filter { point in try point.altitude > 12 && (isSun || engine.altitude(of: .body(.sun), at: point.date, from: place) < -13) }
                // The first good moment if it is soon to be higher, otherwise the best one.
                if let best = good.max(by: { $0.altitude < $1.altitude }) { return best.date }
            }
            return nil
        } then: { model.find(object) }
    }

    /// Goes to the start of the selected satellite's next flight that can be seen, counted from the shown time.
    func showNextPass(_ model: SkyMapModel) {
        guard case .satellite(let number) = model.selection, let satellite = model.satellites[number], let place = model.place, !isSearching else { return }
        isSearching = true
        message = nil
        Task { [engine = model.engine, start = model.clock.date(at: .now)] in
            defer { isSearching = false }
            do {
                // A little later than now, so that a second click finds the following one.
                if let pass = try await SkySatellites.nextVisiblePass(of: satellite, engine: engine, place: place, after: start + 60) { show(pass, in: model) } else {
                    message = "It cannot be seen from here while its orbit data are good enough, until \(PositionText.time(satellite.elements.epoch + SkySatellites.usableDays * 86_400, in: .gmt))."
                }
            } catch { message = "No time could be found. \(error)" }
        }
    }

    /// Follows the satellite from the moment it can first be seen.
    func show(_ pass: SatellitePass, in model: SkyMapModel) {
        guard let start = pass.visible?.from.date else { return }
        // If it is under way right now, the real sky is the better show.
        if start < .now, pass.visible!.until.date > .now { model.returnToNow() } else { model.setDate(start); model.setRate(1) }
        model.find(.satellite(pass.elements.catalogueNumber))
    }

    private func find(_ model: SkyMapModel, orSay failure: String = "", _ search: @escaping @Sendable (AstronomyEngine, GeographicLocation) throws -> Date?, then: @escaping () -> Void = {}) {
        guard let place = model.place, !isSearching else { return }
        isSearching = true
        message = nil
        Task { [engine = model.engine] in
            defer { isSearching = false }
            do {
                guard let date = try await Self.run({ try search(engine, place) }) else {
                    message = failure
                    return
                }
                if abs(date.timeIntervalSinceNow) < 60 { model.returnToNow() } else { model.setDate(date) }
                then()
            } catch { message = "No time could be found. \(error)" }
        }
    }

    @concurrent private static func run(_ work: @Sendable () throws -> Date?) async throws -> Date? { try work() }
}

extension SkyMapModel {
    /// What to follow through a night.
    func target(of object: SkyObject?) -> SkyTarget? {
        guard let object else { return nil }
        if case .body(let body) = object { return .body(body) }
        // Satellites cross the sky many times a day, so they have no single path through a night.
        if case .satellite = object { return nil }
        guard let shown else { return nil }
        return direction(of: object, in: shown.snapshot, at: shown.date).map(SkyTarget.fixed)
    }

    /// Degrees above the horizon in the picture on screen, with refraction.
    func altitude(of object: SkyObject) -> Double? {
        guard let shown, shown.view.isHorizontal, let direction = direction(of: object, in: shown.snapshot, at: shown.date) else { return nil }
        return HorizontalCoordinates(direction: shown.view.fromICRS * direction).refractedAltitude
    }
}
