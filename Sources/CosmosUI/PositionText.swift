import CosmosAstronomy
import CosmosCore
import Foundation

/// Formats angles and distances the way astronomers write them.
enum PositionText {
    static func rightAscension(_ degrees: Double) -> String {
        // Round once, on the smallest unit, so 59.9 s never prints as 60 s.
        let seconds = Int((degrees / 15 * 3_600).rounded()) % 86_400
        return String(format: "%02dh %02dm %02ds", seconds / 3_600, seconds / 60 % 60, seconds % 60)
    }

    static func declination(_ degrees: Double) -> String {
        let seconds = Int((abs(degrees) * 3_600).rounded())
        return String(format: "%@%02d° %02d′ %02d″", degrees < 0 && seconds > 0 ? "−" : "+", seconds / 3_600, seconds / 60 % 60, seconds % 60)
    }

    static func altitude(_ degrees: Double) -> String {
        let rounded = (degrees * 10).rounded() / 10
        return String(format: "%@%.1f°", rounded < 0 ? "−" : "+", abs(rounded))
    }

    static func azimuth(_ degrees: Double) -> String {
        let points = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        return "\(Int(degrees.rounded()) % 360)° \(points[Int((degrees / 45).rounded()) % 8])"
    }

    static func distance(_ position: BodyPosition) -> String {
        position.body == .moon
            ? "\(position.distance.formatted(.number.precision(.fractionLength(0)))) km"
            : "\(position.distanceInAU.formatted(.number.precision(.fractionLength(3)))) AU"
    }

    /// With words for large numbers: "4.246", "26,995", "2.48 million".
    static func large(_ value: Double) -> String {
        func text(_ value: Double, _ digits: Int) -> String { value.formatted(.number.precision(.significantDigits(1...digits))) }
        for (size, word) in [(1e15, "quadrillion"), (1e12, "trillion"), (1e9, "billion"), (1e6, "million")] where value >= size * 0.9995 { return "\(text(value / size, 3)) \(word)" }
        return text(value, value < 1_000 ? 4 : 3)
    }

    /// Kilometres up to a few times the Moon's distance, then astronomical units, and light-years from a tenth of one.
    static func length(_ kilometres: Double) -> String {
        if kilometres >= 0.1 * DistantPlace.kilometresPerLightYear { return "\(large(kilometres / DistantPlace.kilometresPerLightYear)) light-years" }
        return kilometres < 3_000_000
            ? "\(kilometres.formatted(.number.precision(.fractionLength(0)))) km"
            : "\((kilometres / 149_597_870.7).formatted(.number.precision(.fractionLength(3)))) AU"
    }

    /// For grid lines: only the units needed. "14h", "14h 20m" or "14h 20m 06s".
    static func shortRightAscension(_ degrees: Double) -> String {
        let seconds = Int((degrees / 15 * 3_600).rounded()) % 86_400
        let (h, m, s) = (seconds / 3_600, seconds / 60 % 60, seconds % 60)
        return s != 0 ? String(format: "%dh %02dm %02ds", h, m, s) : m != 0 ? String(format: "%dh %02dm", h, m) : "\(h)h"
    }

    /// For grid lines: "+15°" or "−5° 30′".
    static func shortDeclination(_ degrees: Double) -> String {
        let seconds = Int((abs(degrees) * 3_600).rounded()), sign = seconds == 0 ? "" : degrees < 0 ? "−" : "+"
        let (d, m, s) = (seconds / 3_600, seconds / 60 % 60, seconds % 60)
        return sign + (s != 0 ? String(format: "%d° %02d′ %02d″", d, m, s) : m != 0 ? String(format: "%d° %02d′", d, m) : "\(d)°")
    }

    static func shortAngle(_ degrees: Double, signed: Bool) -> String {
        let text = abs(degrees).formatted(.number.precision(.fractionLength(0...3)))
        return (signed && abs(degrees) > 1e-9 ? (degrees < 0 ? "−" : "+") : "") + text + "°"
    }

    static func fieldOfView(_ degrees: Double) -> String {
        degrees >= 1 ? "\(degrees.formatted(.number.precision(.significantDigits(2))))°" : "\((degrees * 60).formatted(.number.precision(.significantDigits(2))))′"
    }

    /// An apparent diameter: "31.4′" or "17.2″".
    static func angularSize(_ degrees: Double) -> String {
        let minutes = degrees * 60
        return minutes >= 2 ? "\(minutes.formatted(.number.precision(.fractionLength(1))))′" : "\((minutes * 60).formatted(.number.precision(.significantDigits(3))))″"
    }

    static func duration(_ seconds: Double) -> String {
        Duration.seconds(seconds.rounded()).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
    }

    /// From minutes to millennia, for journeys: "12 min", "3.2 hours", "41 days", "8.4 years".
    static func travelTime(_ seconds: Double) -> String {
        func text(_ value: Double) -> String { value.formatted(.number.precision(.significantDigits(1...(value < 1_000 ? 3 : 4)))) }
        return switch seconds {
        case ..<120: "\(text(seconds)) seconds"
        case ..<7_200: "\(text(seconds / 60)) minutes"
        case ..<172_800: "\(text(seconds / 3_600)) hours"
        case ..<63_115_200: "\(text(seconds / 86_400)) days"
        case ..<3.15e11: "\(text(seconds / 31_557_600)) years"
        default: "\(large(seconds / 31_557_600)) years"
        }
    }

    /// "30,000 km/s, 10% of light speed" or "about 1,900 times light speed".
    static func speed(_ kilometresPerSecond: Double) -> String {
        let share = kilometresPerSecond / 299_792.458
        if share >= 1 { return "\(share < 1_000 ? share.formatted(.number.precision(.significantDigits(2))) : large(Double(String(format: "%.1e", share)) ?? share)) times light speed" }
        let speed = "\(kilometresPerSecond.formatted(.number.precision(.fractionLength(kilometresPerSecond < 100 ? 1 : 0)))) km/s"
        return share < 0.001 ? speed : "\(speed), \(share.formatted(.percent.precision(.significantDigits(1...3)))) of light speed"
    }

    static func spectralType(_ star: CatalogueStar) -> String {
        if star.spectralType.isEmpty { return "–" }
        return star.hasUncertainSpectralType ? "Uncertain" : star.spectralType
    }

    /// Shows three digits only when the parallax is known to better than 1 %.
    static func distance(_ star: CatalogueStar) -> String {
        guard let distance = star.distance, let parallax = star.parallax, let error = star.parallaxError else { return "Uncertain" }
        let digits = error / parallax < 0.01 ? 3 : 2
        return "\(distance.formatted(.number.precision(.significantDigits(digits)))) light-years"
    }

    /// Says how the distance was found, because the methods differ a lot in accuracy.
    static func distance(_ object: DeepSkyObject) -> String {
        guard let distance = object.distance, let method = object.distanceMethod else { return "Not in COSMOS’s data" }
        func text(_ value: Double) -> String { value.formatted(.number.precision(.significantDigits(1...3))) }
        let value = distance >= 1e9 ? "\(text(distance / 1e9)) billion" : distance >= 1e6 ? "\(text(distance / 1e6)) million" : text(distance)
        return switch method {
        case .harris: "About \(value) light-years"
        case .parallax: "About \(value) light-years, from its parallax"
        case .redshift: "Roughly \(value) light-years, estimated from its redshift"
        }
    }

    static func magnitude(_ object: DeepSkyObject) -> String {
        func text(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }
        return switch object.magnitude {
        case .visual(let value): text(value)
        case .blue(let value): "\(text(value)) in blue light"
        case .doubtful: "Withheld: the catalogue’s values conflict"
        case .unknown: "Not in the catalogue"
        }
    }

    static func size(_ object: DeepSkyObject) -> String {
        guard let major = object.majorAxis else { return "Not known" }
        return angularSize(major / 60) + (object.minorAxis.map { $0 == major ? "" : " × \(angularSize($0 / 60))" } ?? "")
    }

    static func coordinates(_ location: GeographicLocation) -> String {
        String(format: "%.3f° %@, %.3f° %@", abs(location.latitude), location.latitude < 0 ? "S" : "N",
               abs(location.longitude), location.longitude < 0 ? "W" : "E")
    }

    /// For example "11:39:45 PM GMT+5:30".
    static func time(_ date: Date, in zone: TimeZone) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .standard, timeZone: zone).timeZone())
    }

    /// Hours and minutes, for times that are not exact to the second in the real sky.
    static func shortTime(_ date: Date, in zone: TimeZone) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone))
    }

    /// For example "Santiago (GMT-3)". The offset is the one in force at `date`.
    static func zone(_ zone: TimeZone, at date: Date) -> String {
        let city = (zone.identifier.split(separator: "/").last.map(String.init) ?? zone.identifier).replacing("_", with: " ")
        return "\(city) (\(date.formatted(Date.FormatStyle(timeZone: zone).timeZone(.localizedGMT(.short)))))"
    }

    static func accuracy(_ metres: Double) -> String {
        Measurement(value: metres, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))
    }
}
