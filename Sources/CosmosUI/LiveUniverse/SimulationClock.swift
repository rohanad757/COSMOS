import Foundation

/// The time a view shows: the real time, or a simulated one that can run fast, backwards or not at all.
struct SimulationClock: Equatable {
    /// Whole years covered by the planetary ephemeris. The clock stops at either end.
    static let range = Date(timeIntervalSince1970: -3_786_825_600)...Date(timeIntervalSince1970: 5_680_281_600)

    struct Speed: Hashable {
        let title: String
        let rate: Double
    }

    static let speeds = [
        Speed(title: "Real Time", rate: 1), Speed(title: "1 Minute per Second", rate: 60), Speed(title: "10 Minutes per Second", rate: 600),
        Speed(title: "1 Hour per Second", rate: 3_600), Speed(title: "1 Day per Second", rate: 86_400), Speed(title: "1 Week per Second", rate: 604_800),
    ]

    /// Simulated seconds per real second. Zero is paused; negative runs backwards.
    private(set) var rate = 1.0
    /// Nil while the clock follows the real time.
    private var start: (simulated: Date, real: Date)?

    var isLive: Bool { start == nil }
    var isPaused: Bool { rate == 0 }

    func date(at real: Date) -> Date {
        guard let start else { return real }
        let date = start.simulated.addingTimeInterval(real.timeIntervalSince(start.real) * rate)
        return min(Self.range.upperBound, max(Self.range.lowerBound, date))
    }

    mutating func setRate(_ rate: Double, at real: Date) {
        start = (date(at: real), real)
        self.rate = rate
    }

    mutating func set(_ date: Date, at real: Date) {
        start = (min(Self.range.upperBound, max(Self.range.lowerBound, date)), real)
    }

    mutating func returnToNow() {
        start = nil
        rate = 1
    }

    static func == (a: Self, b: Self) -> Bool {
        a.rate == b.rate && a.start?.simulated == b.start?.simulated && a.start?.real == b.start?.real
    }
}
