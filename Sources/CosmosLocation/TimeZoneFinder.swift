import CosmosCore
import Foundation

/// Suggests a time zone for a place from macOS's own list of reference cities, without using the network.
///
/// The nearest city is not always in the same zone, especially near borders, so this is only ever a suggestion.
public struct TimeZoneFinder: Sendable {
    private struct City: Sendable {
        let direction: SIMD3<Double>
        let zone: TimeZone
    }

    /// Part of macOS. Readable from inside the sandbox, like the time zone rules themselves.
    public static let systemList = URL(filePath: "/usr/share/zoneinfo/zone.tab")

    private let cities: [City]

    /// Every zone in the list, in alphabetical order.
    public var zones: [TimeZone] { cities.map(\.zone).sorted { $0.identifier < $1.identifier } }

    /// Columns: country code, coordinates, zone name, comments.
    public init(contentsOf url: URL = systemList) throws {
        cities = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").compactMap { line in
            let fields = line.split(separator: "\t")
            guard !line.hasPrefix("#"), fields.count >= 3, let zone = TimeZone(identifier: String(fields[2])),
                  let direction = Self.direction(String(fields[1])) else { return nil }
            return City(direction: direction, zone: zone)
        }
        guard !cities.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
    }

    /// The zone of the nearest reference city, or `home` if both keep the same time all year. Large countries have few
    /// reference cities: the nearest one to Hyderabad is Colombo, but someone in India expects Kolkata.
    public func suggestion(for location: GeographicLocation, home: TimeZone = .current) -> TimeZone? {
        let place = Self.direction(latitude: location.latitude, longitude: location.longitude)
        guard let nearest = cities.max(by: { ($0.direction * place).sum() < ($1.direction * place).sum() })?.zone else { return nil }
        let year = (0..<53).map { Date.now.addingTimeInterval(Double($0) * 7 * 86_400) }
        return year.allSatisfy { nearest.secondsFromGMT(for: $0) == home.secondsFromGMT(for: $0) } ? home : nearest
    }

    /// Reads ISO 6709 text: "+5130-00007" or, with seconds, "+404251-0740023".
    private static func direction(_ text: String) -> SIMD3<Double>? {
        guard let split = text.dropFirst().firstIndex(where: { $0 == "+" || $0 == "-" }),
              let latitude = degrees(text[..<split], degreeDigits: 2), let longitude = degrees(text[split...], degreeDigits: 3) else { return nil }
        return direction(latitude: latitude, longitude: longitude)
    }

    private static func degrees(_ text: Substring, degreeDigits: Int) -> Double? {
        let digits = text.dropFirst()
        guard digits.count == degreeDigits + 2 || digits.count == degreeDigits + 4,
              let whole = Double(digits.prefix(degreeDigits)), let minutes = Double(digits.dropFirst(degreeDigits).prefix(2)) else { return nil }
        let seconds = Double(digits.dropFirst(degreeDigits + 2)) ?? 0
        return (text.first == "-" ? -1 : 1) * (whole + minutes / 60 + seconds / 3_600)
    }

    private static func direction(latitude: Double, longitude: Double) -> SIMD3<Double> {
        let (b, l) = (latitude * .pi / 180, longitude * .pi / 180)
        return SIMD3(cos(b) * cos(l), cos(b) * sin(l), sin(b))
    }
}
