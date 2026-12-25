import CERFA
import Foundation

/// How Earth is turned at one instant, beyond what precession and nutation predict.
public struct EarthOrientation: Equatable, Sendable {
    public enum Basis: Sendable { case measured, predicted, assumed }

    public let basis: Basis
    /// Seconds.
    public let ut1MinusUTC: Double
    /// Polar motion, in arcseconds.
    public let poleX: Double
    public let poleY: Double

    /// Used where no data exists: UT1 equal to UTC and no polar motion.
    public static let assumed = EarthOrientation(basis: .assumed, ut1MinusUTC: 0, poleX: 0, poleY: 0)
}

/// Daily Earth-orientation values from the IERS file finals2000A.all. The column layout is described at
/// https://maia.usno.navy.mil/ser7/readme.finals2000A.
public struct EarthOrientationTable: Sendable {
    public enum LoadError: Error, Equatable, Sendable { case invalidFile }

    private struct Day: Sendable {
        /// UT1 - TAI. Unlike UT1 - UTC it does not jump at leap seconds, so it can be interpolated.
        let ut1MinusTAI: Double
        let poleX: Double
        let poleY: Double
    }

    private static let unixEpoch = 40_587 // Modified Julian Date of 1970-01-01
    private let firstDay: Int             // Modified Julian Date
    private let days: [Day]
    private let lastMeasuredDay: Int

    /// The last day with measured values.
    public var measuredThrough: Date { Self.date(lastMeasuredDay) }
    /// The last day with any values.
    public var predictedThrough: Date { Self.date(firstDay + days.count - 1) }

    public init(contentsOf url: URL) throws {
        var days: [Day] = [], first = 0, lastMeasured = 0
        for line in try Data(contentsOf: url).split(separator: UInt8(ascii: "\n")) {
            func text(_ start: Int, _ length: Int) -> String {
                String(decoding: line.dropFirst(start).prefix(length), as: UTF8.self).trimmingCharacters(in: .whitespaces)
            }
            // The file ends with dates that have no values yet.
            let flag = text(57, 1)
            if flag.isEmpty { break }
            guard flag == "I" || flag == "P", let modifiedJulianDate = Double(text(7, 8)), let ut1 = Double(text(58, 10)),
                  let poleX = Double(text(18, 9)), let poleY = Double(text(37, 9)), abs(ut1) < 1 else { throw LoadError.invalidFile }
            let day = Int(modifiedJulianDate)
            if days.isEmpty { first = day }
            guard day == first + days.count else { throw LoadError.invalidFile }
            if flag == "I" { lastMeasured = day }
            days.append(Day(ut1MinusTAI: ut1 - Self.taiMinusUTC(day), poleX: poleX, poleY: poleY))
        }
        guard days.count > 1, lastMeasured > 0 else { throw LoadError.invalidFile }
        self.days = days
        firstDay = first
        lastMeasuredDay = lastMeasured
    }

    /// Interpolated linearly between midnights. Returns `.assumed` outside the table.
    public func orientation(at date: Date) -> EarthOrientation {
        let elapsed = date.timeIntervalSince1970 / 86_400
        let midnight = elapsed.rounded(.down)
        let day = Self.unixEpoch + Int(midnight), index = day - firstDay
        guard index >= 0, index + 1 < days.count else { return .assumed }
        let (a, b, t) = (days[index], days[index + 1], elapsed - midnight)
        func mix(_ from: Double, _ to: Double) -> Double { from + (to - from) * t }
        return EarthOrientation(basis: day < lastMeasuredDay ? .measured : .predicted,
                                ut1MinusUTC: mix(a.ut1MinusTAI, b.ut1MinusTAI) + Self.taiMinusUTC(day),
                                poleX: mix(a.poleX, b.poleX), poleY: mix(a.poleY, b.poleY))
    }

    private static func taiMinusUTC(_ day: Int) -> Double {
        var year: Int32 = 0, month: Int32 = 0, dayOfMonth: Int32 = 0, fraction = 0.0, seconds = 0.0
        eraJd2cal(2_400_000.5, Double(day), &year, &month, &dayOfMonth, &fraction)
        eraDat(year, month, dayOfMonth, 0, &seconds)
        return seconds
    }

    private static func date(_ day: Int) -> Date { Date(timeIntervalSince1970: Double(day - unixEpoch) * 86_400) }
}
