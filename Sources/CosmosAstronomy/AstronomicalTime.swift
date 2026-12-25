import CERFA
import Foundation

/// Marker types for time scales. `Epoch<TT>` and `Epoch<UT1>` are different types, so they cannot be mixed up.
public enum UTC: Sendable {}
public enum UT1: Sendable {}
public enum TT: Sendable {}
public enum TDB: Sendable {}

/// A Julian Date split in two to keep sub-microsecond precision.
public struct Epoch<Scale: Sendable>: Equatable, Sendable {
    public let day: Double
    public let fraction: Double

    public init(day: Double, fraction: Double) {
        self.day = day
        self.fraction = fraction
    }

    public var julianDate: Double { day + fraction }

    /// The same instant re-expressed on a scale that is `seconds` ahead.
    func converted<Other>(to _: Other.Type, adding seconds: Double) -> Epoch<Other> {
        Epoch<Other>(day: day, fraction: fraction + seconds / 86_400)
    }
}

extension Epoch<TDB> {
    /// Seconds since J2000.0, the time argument of JPL ephemerides.
    var secondsSinceJ2000: Double { ((day - 2_451_545) + fraction) * 86_400 }
}

/// One instant on every scale the astronomy engine needs.
///
/// - UT1 (Earth's rotation) comes from UTC and an `EarthOrientation`, measured or predicted. Where there is no data it is
///   taken equal to UTC. Civil time has kept them within 0.9 s since 1972, which moves the sky by at most 14 arcseconds.
/// - From 1960 on, TT comes from ERFA's leap-second table. Future leap seconds are unknown, so the last value is held.
/// - Before 1960 there was no UTC. Civil time is read as UT1, and TT comes from the Espenak and Meeus polynomials,
///   which can differ by a few seconds from other models.
public struct AstronomicalTime: Equatable, Sendable {
    /// Civil time.
    public let utc: Epoch<UTC>
    public let ut1: Epoch<UT1>
    public let tt: Epoch<TT>
    public let tdb: Epoch<TDB>
    public let orientation: EarthOrientation

    public init(_ date: Date, orientation: EarthOrientation) {
        let seconds = date.timeIntervalSince1970
        let days = (seconds / 86_400).rounded(.down)
        let utc = Epoch<UTC>(day: 2_440_587.5 + days, fraction: (seconds - days * 86_400) / 86_400)
        self.init(utc: utc, ttMinusUTC: Self.ttMinusUTC(at: utc), orientation: orientation)
    }

    init(utc: Epoch<UTC>, ttMinusUTC: Double, orientation: EarthOrientation) {
        self.utc = utc
        self.orientation = orientation
        ut1 = utc.converted(to: UT1.self, adding: orientation.ut1MinusUTC)
        tt = utc.converted(to: TT.self, adding: ttMinusUTC)
        // TDB differs from TT by under 2 ms, so TT serves as the argument of its own correction.
        tdb = tt.converted(to: TDB.self, adding: eraDtdb(tt.day, tt.fraction, ut1.fraction, 0, 0, 0))
    }

    /// TT minus civil time, in seconds.
    public var ttMinusUTC: Double { ((tt.day - utc.day) + (tt.fraction - utc.fraction)) * 86_400 }

    static func ttMinusUTC(at time: Epoch<UTC>) -> Double {
        var year: Int32 = 0, month: Int32 = 0, day: Int32 = 0, fraction = 0.0
        eraJd2cal(time.day, time.fraction, &year, &month, &day, &fraction)
        if year >= 1960 {
            var taiMinusUTC = 0.0
            eraDat(year, month, day, fraction, &taiMinusUTC)
            return taiMinusUTC + 32.184
        }
        return historicalDeltaT(year: 2_000 + (time.julianDate - 2_451_544.5) / 365.2425)
    }

    /// Espenak and Meeus, https://eclipse.gsfc.nasa.gov/SEcat5/deltatpoly.html, for 1800 to 1961.
    private static func historicalDeltaT(year: Double) -> Double {
        func polynomial(_ origin: Double, _ coefficients: [Double]) -> Double {
            coefficients.reversed().reduce(0) { $0 * (year - origin) + $1 }
        }
        return switch year {
        case ..<1860:
            polynomial(1800, [13.72, -0.332447, 0.0068612, 0.0041116, -0.00037436, 0.0000121272, -0.0000001699, 0.000000000875])
        case ..<1900: polynomial(1860, [7.62, 0.5737, -0.251754, 0.01680668, -0.0004473624, 1 / 233_174])
        case ..<1920: polynomial(1900, [-2.79, 1.494119, -0.0598939, 0.0061966, -0.000197])
        case ..<1941: polynomial(1920, [21.20, 0.84493, -0.076100, 0.0020936])
        default: polynomial(1950, [29.07, 0.407, -1 / 233, 1 / 2_547])
        }
    }
}
