import CosmosCore
import Foundation
import simd

/// The path of a spacecraft through the solar system, as calculated by its navigators and served by JPL Horizons.
public struct Trajectory: Sendable, Equatable {
    /// Barycentric Dynamical Time as Julian dates, rising.
    public let times: [Double]
    /// Kilometres from the Sun's centre, on ICRS axes.
    public let positions: [SIMD3<Double>]
    /// Kilometres per second.
    public let velocities: [SIMD3<Double>]
    /// The trajectory solution that JPL used.
    public let solution: String

    public enum ReadError: Error, Equatable, Sendable {
        /// The file holds nothing outside these dates.
        case endsBefore(Date), startsAfter(Date)
        case refused(String)
    }

    /// Reads the text form of a table of vectors.
    public init(_ data: Data) throws(ReadError) {
        let text = String(decoding: data, as: UTF8.self)
        guard let start = text.range(of: "$$SOE"), let end = text.range(of: "$$EOE", range: start.upperBound..<text.endIndex) else {
            for (words, isEnd) in [("after A.D. ", true), ("prior to A.D. ", false)] {
                if text.contains("No ephemeris for target"), let place = text.range(of: words), let date = Self.date(text[place.upperBound...].prefix(20)) {
                    throw isEnd ? .endsBefore(date) : .startsAfter(date)
                }
            }
            throw .refused(String(text.split(whereSeparator: \.isNewline).last { !$0.hasPrefix("API") && !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? "No answer").trimmed(200))
        }
        guard text.contains("Output units    : KM-S"), text.contains("Reference frame : ICRF"), text.contains("Center body name: Sun (10)") else { throw .refused("Unexpected units or axes") }
        var times: [Double] = [], positions: [SIMD3<Double>] = [], velocities: [SIMD3<Double>] = []
        for line in text[start.upperBound..<end.lowerBound].split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count >= 8, let time = Double(parts[0]), time > times.last ?? 0 else { throw .refused("Unreadable row") }
            let v = parts[2..<8].compactMap(Double.init)
            guard v.count == 6, v.allSatisfy({ $0.isFinite && abs($0) < 1e13 }) else { throw .refused("Unreadable row") }
            times.append(time)
            positions.append(SIMD3(v[0], v[1], v[2]))
            velocities.append(SIMD3(v[3], v[4], v[5]))
        }
        guard times.count > 1 else { throw .refused("Too few rows") }
        self.times = times
        self.positions = positions
        self.velocities = velocities
        solution = text.range(of: "Target body name:").flatMap { place in
            let line = text[place.upperBound...].prefix { !$0.isNewline }
            return line.range(of: "{source: ").map { String(line[$0.upperBound...].prefix { $0 != "}" }).trimmed(60) }
        } ?? ""
    }

    /// 2027-JAN-13 00:01:09
    private static func date(_ text: Substring) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = "yyyy-MMM-dd HH:mm:ss"
        return formatter.date(from: String(text))
    }

    /// Smoothly between two rows, using the speeds at both. Nil outside the table.
    /// Times between which straight lines look like the curve: more of them where the path bends, by at most one degree each.
    public func drawingTimes() -> [Double] {
        guard var result = times.first.map({ [$0] }) else { return [] }
        for i in 1..<max(1, times.count) {
            let u = velocities[i - 1], v = velocities[i], sizes = (u * u).sum().squareRoot() * (v * v).sum().squareRoot()
            let angle = sizes > 0 ? acos(max(-1, min(1, (u * v).sum() / sizes))) * 180 / .pi : 0
            let parts = max(1, min(24, Int(angle.rounded(.up))))
            for part in 1...parts { result.append(part == parts ? times[i] : times[i - 1] + (times[i] - times[i - 1]) * Double(part) / Double(parts)) }
        }
        return result
    }

    public func state(at time: Double) -> (position: SIMD3<Double>, velocity: SIMD3<Double>)? {
        guard let first = times.first, let last = times.last, time >= first, time <= last else { return nil }
        var low = 0, high = times.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if times[middle] <= time { low = middle } else { high = middle }
        }
        let step = (times[high] - times[low]) * 86_400, t = (time - times[low]) * 86_400 / step
        let (a, b) = (positions[low], positions[high]), (u, v) = (velocities[low] * step, velocities[high] * step)
        let c = 3 * (b - a) - 2 * u - v, d = 2 * (a - b) + u + v
        return (a + t * (u + t * (c + t * d)), (u + t * (2 * c + t * 3 * d)) / step)
    }
}
