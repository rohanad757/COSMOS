import CosmosCore
import CosmosMissions
import CosmosOrbits
import Foundation

/// Wording for Space Missions.
enum MissionText {
    /// "3 minutes", "5 hours", "2 days".
    static func age(_ seconds: TimeInterval) -> String {
        let seconds = abs(seconds)
        func text(_ value: Double, _ unit: String) -> String { let n = Int(value.rounded(.down)); return "\(n.formatted()) \(unit)\(n == 1 ? "" : "s")" }
        return switch seconds {
        case ..<60: "less than a minute"
        case ..<3_600: text(seconds / 60, "minute")
        case ..<172_800: text(seconds / 3_600, "hour")
        default: text(seconds / 86_400, "day")
        }
    }

    static func ago(_ date: Date, now: Date) -> String { "\(age(now.timeIntervalSince(date))) ago" }

    /// How far a predicted position may be off. Orbits near the ground are the least predictable, because the air's density changes.
    static func uncertainty(of satellite: MeanElements, at date: Date) -> String {
        let days = abs(date.timeIntervalSince(satellite.epoch)) / 86_400
        if days > 14 { return "Only a rough idea this far from the orbit data" }
        guard satellite.orbitClass == .low else { return days < 3 ? "A few kilometres" : "Possibly tens of kilometres" }
        return switch days {
        case ..<1: "A few kilometres"
        case ..<3: "Up to about 10 km"
        case ..<7: "Possibly tens of kilometres"
        default: "Possibly hundreds of kilometres"
        }
    }

    /// The year of launch, from a designator such as 1998-067A.
    static func launchYear(_ designator: String) -> String? {
        guard let year = designator.split(separator: "-").first, year.count == 4, Int(year) != nil else { return nil }
        return String(year)
    }

    static func coordinates(_ point: GroundPoint) -> String {
        String(format: "%.1f° %@, %.1f° %@", abs(point.latitude), point.latitude < 0 ? "S" : "N", abs(point.longitude), point.longitude < 0 ? "W" : "E")
    }

    static func kilometres(_ value: Double) -> String { "\(value.formatted(.number.precision(.fractionLength(0)))) km" }

    /// No more exact than the source: "26 Dec 2026 at 19:18", "January 2027", "Quarter 1, 2027".
    static func time(of launch: Launch, in zone: TimeZone) -> String {
        func text(_ style: Date.FormatStyle, _ zone: TimeZone) -> String { var style = style; style.timeZone = zone; return launch.time.formatted(style) }
        let day = Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated).year()
        return switch launch.precision {
        case .second, .minute: text(day.hour().minute().timeZone(), zone)
        case .hour: "\(text(day.hour().timeZone(), zone)), to the hour"
        // Days and months are meant in UTC and must not shift with the time zone.
        case .day: "\(text(day, .gmt)), time not set"
        case .month: "\(text(Date.FormatStyle().month(.wide).year(), .gmt)), day not set"
        case .vague(let name): "\(name), \(text(Date.FormatStyle().year(), .gmt))"
        }
    }

    /// "T−1 d 04:23:10". Nil if the time is not known to the minute.
    static func countdown(to launch: Launch, now: Date) -> String? {
        guard launch.hasClockTime else { return nil }
        let seconds = Int(launch.time.timeIntervalSince(now).rounded(.up))
        guard seconds > 0 else { return nil }
        let clock = String(format: "%02d:%02d:%02d", seconds / 3_600 % 24, seconds / 60 % 60, seconds % 60)
        return "T−" + (seconds >= 86_400 ? "\(seconds / 86_400) d " : "") + clock
    }

    static func date(_ milestone: Probe.Milestone) -> String {
        let months = DateFormatter().shortStandaloneMonthSymbols ?? []
        return [milestone.day > 0 ? "\(milestone.day)" : nil, (1...months.count).contains(milestone.month) ? months[milestone.month - 1] : nil, "\(milestone.year)"].compactMap(\.self).joined(separator: " ")
    }

    static func dataRate(_ bits: Double) -> String {
        func text(_ value: Double) -> String { value.formatted(.number.precision(.significantDigits(1...3))) }
        return bits >= 1e6 ? "\(text(bits / 1e6)) Mbit/s" : bits >= 1e3 ? "\(text(bits / 1e3)) kbit/s" : "\(text(bits)) bit/s"
    }

    static func signal(_ signals: [DeepSpaceNetworkStatus.Signal]) -> String {
        let down = signals.filter(\.isDownlink), up = signals.contains { !$0.isDownlink }
        var parts: [String] = []
        if let best = down.filter(\.carriesData).max(by: { $0.dataRate < $1.dataRate }) {
            parts.append(best.dataRate > 0 ? "receiving data at \(dataRate(best.dataRate))" : "receiving data")
        } else if !down.isEmpty { parts.append("receiving a carrier signal") }
        if up { parts.append("sending") }
        return parts.joined(separator: ", ")
    }
}
