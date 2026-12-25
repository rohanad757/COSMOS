import Foundation

/// A Julian Date on the UTC scale.
///
/// UTC only: planetary calculations need TT or TDB, which are separate types arriving with the astronomy engine.
/// Unix time ignores leap seconds, so this is ambiguous during a leap second itself.
public struct JulianDateUTC: Equatable, Comparable, Sendable {
    /// Julian Date of 1970-01-01 00:00 UTC.
    public static let unixEpoch = 2_440_587.5

    public let value: Double

    public init(_ date: Date) {
        value = Self.unixEpoch + date.timeIntervalSince1970 / 86_400
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.value < rhs.value }
}
