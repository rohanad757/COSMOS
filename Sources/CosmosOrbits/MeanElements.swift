import Foundation

/// The averaged orbit of one satellite, as published by the US Space Force and passed on by CelesTrak.
///
/// These numbers only make sense together with SGP4. Putting them into Kepler's equations gives wrong positions.
public struct MeanElements: Equatable, Sendable, Identifiable {
    public var name: String
    /// Launch year, launch of that year and piece, such as 1998-067A.
    public var designator: String
    public var catalogueNumber: Int
    /// The moment the elements describe, UTC.
    public var epoch: Date
    /// Revolutions per day.
    public var meanMotion: Double
    public var eccentricity: Double
    /// Degrees.
    public var inclination: Double, ascendingNode: Double, argumentOfPerigee: Double, meanAnomaly: Double
    /// How strongly air slows the satellite, per Earth radius.
    public var drag: Double

    public var id: Int { catalogueNumber }

    public init(name: String, designator: String, catalogueNumber: Int, epoch: Date, meanMotion: Double, eccentricity: Double, inclination: Double,
                ascendingNode: Double, argumentOfPerigee: Double, meanAnomaly: Double, drag: Double) {
        self.name = name
        self.designator = designator
        self.catalogueNumber = catalogueNumber
        self.epoch = epoch
        self.meanMotion = meanMotion
        self.eccentricity = eccentricity
        self.inclination = inclination
        self.ascendingNode = ascendingNode
        self.argumentOfPerigee = argumentOfPerigee
        self.meanAnomaly = meanAnomaly
        self.drag = drag
    }

    /// Minutes for one revolution.
    public var period: Double { 1_440 / meanMotion }

    public enum OrbitClass: String, CaseIterable, Sendable {
        case low = "Low Earth orbit", medium = "Medium Earth orbit", geosynchronous = "Geosynchronous orbit", other = "High or elongated orbit"
    }

    /// Low: a revolution within 128 minutes. Medium: 2 to 22.5 hours and nearly round. Geosynchronous: one turn a day.
    public var orbitClass: OrbitClass {
        if eccentricity < 0.25, meanMotion > 11.25 { return .low }
        if eccentricity < 0.25, (0.99...1.01).contains(meanMotion) { return .geosynchronous }
        if eccentricity < 0.25, meanMotion > 1.0667 { return .medium }
        return .other
    }
}

/// Reads CelesTrak's CSV form of the CCSDS Orbit Mean-Elements Message.
public enum ElementsFile {
    public enum ReadError: Error, Equatable, Sendable {
        case missingColumn(String)
        /// The answer holds no usable satellite.
        case empty
    }

    /// Rows that are damaged, or meant for another theory than SGP4, are left out and counted.
    public static func read(_ data: Data) throws(ReadError) -> (elements: [MeanElements], skipped: Int) {
        let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
        guard let first = lines.first else { throw .empty }
        let header = fields(first)
        var columns: [String: Int] = [:]
        for (index, name) in header.enumerated() where columns[name] == nil { columns[name] = index }
        for name in ["OBJECT_NAME", "OBJECT_ID", "EPOCH", "MEAN_MOTION", "ECCENTRICITY", "INCLINATION", "RA_OF_ASC_NODE", "ARG_OF_PERICENTER",
                     "MEAN_ANOMALY", "NORAD_CAT_ID", "BSTAR"] where columns[name] == nil { throw .missingColumn(name) }

        var elements: [MeanElements] = [], seen: Set<Int> = []
        for line in lines.dropFirst() {
            let row = fields(line)
            func text(_ name: String) -> String { columns[name].flatMap { row.indices.contains($0) ? row[$0] : nil } ?? "" }
            func number(_ name: String, in range: ClosedRange<Double>) -> Double? {
                Double(text(name)).flatMap { range.contains($0) ? $0 : nil }
            }
            // Type 4 is SGP4-XP, whose numbers mean something else.
            guard ["", "0", "2"].contains(text("EPHEMERIS_TYPE")), let catalogueNumber = Int(text("NORAD_CAT_ID")), catalogueNumber > 0,
                  let epoch = date(text("EPOCH")), let motion = number("MEAN_MOTION", in: 0.01...20), let eccentricity = number("ECCENTRICITY", in: 0...0.9999),
                  let inclination = number("INCLINATION", in: 0...180), let node = number("RA_OF_ASC_NODE", in: -360...360),
                  let perigee = number("ARG_OF_PERICENTER", in: -360...360), let anomaly = number("MEAN_ANOMALY", in: -360...360),
                  let drag = number("BSTAR", in: -10...10), seen.insert(catalogueNumber).inserted else { continue }
            let name = String(text("OBJECT_NAME").prefix(80))
            elements.append(MeanElements(name: name.isEmpty ? "Object \(catalogueNumber)" : name, designator: String(text("OBJECT_ID").prefix(20)),
                                         catalogueNumber: catalogueNumber, epoch: epoch, meanMotion: motion, eccentricity: eccentricity,
                                         inclination: inclination, ascendingNode: node, argumentOfPerigee: perigee, meanAnomaly: anomaly, drag: drag))
        }
        guard !elements.isEmpty else { throw .empty }
        return (elements, lines.count - 1 - elements.count)
    }

    /// Splits at commas outside quotation marks.
    private static func fields(_ line: Substring) -> [String] {
        var result: [String] = [], current = "", isQuoted = false
        for character in line {
            switch character {
            case "\"": isQuoted.toggle()
            case "," where !isQuoted:
                result.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            default: current.append(character)
            }
        }
        return result + [current.trimmingCharacters(in: .whitespaces)]
    }

    /// 2026-12-24T17:39:05.014944, always UTC. Foundation's own readers drop everything below a millisecond, in which a satellite moves 8 m.
    static func date(_ text: String) -> Date? {
        let parts = text.split(separator: "T")
        guard parts.count == 2 else { return nil }
        let day = parts[0].split(separator: "-").compactMap { Int($0) }, time = parts[1].split(separator: ":")
        guard day.count == 3, time.count == 3, (1957...2200).contains(day[0]), (1...12).contains(day[1]), (1...31).contains(day[2]),
              let hour = Int(time[0]), let minute = Int(time[1]), let second = Double(time[2]),
              (0...23).contains(hour), (0...59).contains(minute), (0..<61).contains(second) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let midnight = calendar.date(from: DateComponents(year: day[0], month: day[1], day: day[2])) else { return nil }
        return midnight.addingTimeInterval(Double(hour * 3_600 + minute * 60) + second)
    }
}
