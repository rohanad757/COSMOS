import CosmosAstronomy
import CosmosCore
import Foundation
import simd

/// One flight of a satellite across the sky of one place.
public struct SatellitePass: Sendable, Identifiable, Equatable {
    public struct Moment: Sendable, Equatable {
        public var date: Date
        public var direction: HorizontalCoordinates
        /// Kilometres.
        public var distance: Double
    }

    public var elements: MeanElements
    /// Where it climbs above, and sinks below, the lowest altitude asked for. Also where the search began or ended.
    public var rise: Moment, highest: Moment, set: Moment
    /// While the satellite is in sunlight and the sky dark enough. Nil if that does not happen.
    public var visible: (from: Moment, highest: Moment, until: Moment)?
    /// True when it fades because it enters Earth's shadow and not because it sinks.
    public var endsInShadow = false

    /// Whether the orbit data are too old by then for a time to the minute.
    public var isFarOff: Bool { elements.orbitClass == .low && rise.date.timeIntervalSince(elements.epoch) > 4 * 86_400 }

    public var id: String { "\(elements.catalogueNumber) \(rise.date.timeIntervalSince1970)" }

    public static func == (a: Self, b: Self) -> Bool {
        a.elements == b.elements && a.rise == b.rise && a.highest == b.highest && a.set == b.set && a.visible?.from == b.visible?.from
            && a.visible?.until == b.visible?.until && a.endsInShadow == b.endsInShadow
    }
}

/// Finds passes over one place. Earth's rotation and the Sun are worked out once and shared by all satellites.
public struct PassFinder: Sendable {
    /// Degrees. Lower down, houses, trees and haze usually hide a satellite.
    public static let lowestAltitude = 10.0
    /// Degrees. With the Sun this far below the horizon, bright satellites stand out.
    public static let darkSun = -6.0
    static let step = 30.0

    public let station: GroundStation
    public let interval: DateInterval
    private let engine: AstronomyEngine
    /// Every `step` seconds.
    private let turns: [simd_double3x3]
    private let sunAltitudes: [Double]

    public init(engine: AstronomyEngine, place: GeographicLocation, interval: DateInterval) throws {
        self.engine = engine
        self.interval = interval
        let station = GroundStation(place)
        self.station = station
        let count = Int((interval.duration / Self.step).rounded(.up)) + 1
        turns = (0..<count).map { AstronomyEngine.fromTEME(at: engine.time(at: interval.start + Double($0) * Self.step)) }
        // The Sun moves slowly, so every ten minutes is enough, with straight lines between.
        let coarse = try stride(from: 0, through: interval.duration + 600, by: 600).map { seconds in
            try Self.sunAltitude(engine: engine, station: station, date: interval.start + seconds)
        }
        sunAltitudes = (0..<count).map { index in
            let place = Double(index) * Self.step / 600, low = min(Int(place), coarse.count - 2)
            return coarse[low] + (coarse[low + 1] - coarse[low]) * (place - Double(low))
        }
    }

    private static func sunAltitude(engine: AstronomyEngine, station: GroundStation, date: Date) throws -> Double {
        station.look(at: try engine.earthFrame(at: engine.time(at: date)).sun).direction.altitude
    }

    /// Passes that reach `lowestAltitude`. `onlyVisible` leaves out those that nobody could see, and is faster.
    public func passes(of satellite: SGP4, onlyVisible: Bool = false) -> [SatellitePass] {
        let lowest = sin(Self.lowestAltitude * .pi / 180)
        /// The sine of the altitude, or nil once the orbit stops making sense.
        func height(_ index: Int) -> Double? {
            guard let state = try? satellite.state(at: interval.start + Double(index) * Self.step) else { return nil }
            return station.sineOfAltitude(of: turns[index] * state.position)
        }
        var result: [SatellitePass] = [], before: Double?, last: Double?, start: Int?, top = (index: 0, height: -1.0)
        for index in turns.indices {
            // Nothing is visible by day, so skip ahead unless a pass is under way.
            if onlyVisible, start == nil, sunAltitudes[index] > Self.darkSun + 3 { (before, last) = (nil, nil); continue }
            let now = height(index)
            if let now, now > lowest {
                if start == nil { (start, top) = (index, (index, now)) } else if now > top.height { top = (index, now) }
            } else if let begun = start {
                if let pass = refine(satellite, from: begun, to: index, top: top.index, lowest: lowest) { result.append(pass) }
                start = nil
            } else if let a = before, let b = last, let c = now, b > a, b >= c, b > lowest - 0.12 {
                // A low pass can rise and set between two samples.
                if let pass = refine(satellite, from: index - 1, to: index - 1, top: index - 1, lowest: lowest) { result.append(pass) }
            }
            (before, last) = (last, now)
            if now == nil { break }
        }
        if let begun = start, let pass = refine(satellite, from: begun, to: turns.count - 1, top: top.index, lowest: lowest) { result.append(pass) }
        return onlyVisible ? result.filter { $0.visible != nil } : result
    }

    private func position(of satellite: SGP4, at date: Date) -> SIMD3<Double>? {
        (try? satellite.state(at: date)).map { AstronomyEngine.fromTEME(at: engine.time(at: date)) * $0.position }
    }

    private func moment(_ satellite: SGP4, at date: Date) -> SatellitePass.Moment? {
        position(of: satellite, at: date).map {
            let look = station.look(at: $0)
            return .init(date: date, direction: look.direction, distance: look.distance)
        }
    }

    private func refine(_ satellite: SGP4, from: Int, to: Int, top: Int, lowest: Double) -> SatellitePass? {
        func date(_ index: Int) -> Date { interval.start + Double(min(max(index, 0), turns.count - 1)) * Self.step }
        func height(_ date: Date) -> Double { position(of: satellite, at: date).map(station.sineOfAltitude) ?? -1 }

        // The highest point, by narrowing down from both sides.
        var low = date(top - 1), high = date(top + 1)
        for _ in 0..<32 where high.timeIntervalSince(low) > 0.05 {
            let third = high.timeIntervalSince(low) / 3, a = low + third, b = high - third
            if height(a) < height(b) { low = a } else { high = b }
        }
        let highest = low + high.timeIntervalSince(low) / 2
        guard height(highest) > lowest else { return nil }
        /// `inside` holds, `outside` does not.
        func edge(inside: Date, outside: Date, _ holds: (Date) -> Bool) -> Date {
            if holds(outside) { return outside }
            var (inside, outside) = (inside, outside)
            while abs(outside.timeIntervalSince(inside)) > 0.05 {
                let middle = inside + outside.timeIntervalSince(inside) / 2
                if holds(middle) { inside = middle } else { outside = middle }
            }
            return inside
        }
        let rises = edge(inside: min(highest, date(from)), outside: min(highest, date(from - 1))) { height($0) > lowest }
        let sets = edge(inside: max(highest, date(to - 1)), outside: max(highest, date(to))) { height($0) > lowest }
        guard let rise = moment(satellite, at: rises), let peak = moment(satellite, at: highest), let set = moment(satellite, at: sets) else { return nil }
        var pass = SatellitePass(elements: satellite.elements, rise: rise, highest: peak, set: set)

        // The longest part that can be seen.
        func isLit(_ date: Date) -> Bool {
            guard let place = position(of: satellite, at: date), let sun = sun(at: date) else { return false }
            return Sunlight(at: place, sun: sun) == .full
        }
        func isDark(_ date: Date) -> Bool { sun(at: date).map { station.look(at: $0).direction.altitude < Self.darkSun } ?? false }
        func isVisible(_ date: Date) -> Bool { isDark(date) && isLit(date) }
        let seconds = sets.timeIntervalSince(rises), parts = max(2, min(400, Int(seconds / 10)))
        let samples = (0...parts).map { rises + seconds * Double($0) / Double(parts) }
        var best: Range<Int>?, begun: Int?
        for (index, sample) in (samples + [.distantFuture]).enumerated() {
            if index < samples.count, isVisible(sample) { begun = begun ?? index; continue }
            if let first = begun, index - first > best?.count ?? 0 { best = first..<index }
            begun = nil
        }
        if let best {
            let first = best.lowerBound == 0 ? rises : edge(inside: samples[best.lowerBound], outside: samples[best.lowerBound - 1], isVisible)
            let last = best.upperBound == samples.count ? sets : edge(inside: samples[best.upperBound - 1], outside: samples[best.upperBound], isVisible)
            if let from = moment(satellite, at: first), let until = moment(satellite, at: last), let middle = moment(satellite, at: min(last, max(first, highest))) {
                pass.visible = (from, middle, until)
                pass.endsInShadow = last < sets && isDark(last + 0.2)
            }
        }
        return pass
    }

    /// Kilometres on axes that turn with Earth.
    private func sun(at date: Date) -> SIMD3<Double>? { try? engine.earthFrame(at: engine.time(at: date)).sun }

    /// The way across the sky, for drawing.
    public func track(of pass: SatellitePass, count: Int = 60) -> [SatellitePass.Moment] {
        guard let satellite = try? SGP4(pass.elements) else { return [] }
        return (0...count).compactMap { moment(satellite, at: pass.rise.date + pass.set.date.timeIntervalSince(pass.rise.date) * Double($0) / Double(count)) }
    }
}
