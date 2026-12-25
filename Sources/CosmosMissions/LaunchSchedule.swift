import CosmosCore
import Foundation

/// One planned rocket launch, from Launch Library 2.
public struct Launch: Identifiable, Sendable, Equatable {
    /// How exactly the time is known.
    public enum Precision: Sendable, Equatable {
        case second, minute, hour, day, month
        /// Such as "Quarter 1".
        case vague(String)
    }

    public var id: String
    public var name: String
    public var time: Date
    public var precision: Precision
    public var status: String, statusMeaning: String
    public var rocket: String, operatorName: String
    public var mission: String?, purpose: String?, orbit: String?
    public var pad: String, site: String
    public var updated: Date?

    /// Whether a countdown makes sense.
    public var hasClockTime: Bool { precision == .second || precision == .minute }
}

public enum LaunchSchedule {
    public static let request = DownloadRequest(
        provider: .launchLibrary, key: "launches",
        url: URL(string: "https://ll.thespacedevs.com/2.3.0/launches/upcoming/?limit=30&mode=normal&hide_recent_previous=true")!, interval: 3_600) { _ = try read($0) }

    public static func read(_ data: Data) throws -> [Launch] {
        try decoder.decode(Page<Answer>.self, from: data).results.compactMap(\.value).map { answer in
            let mission = answer.mission
            return Launch(id: answer.id, name: answer.name.trimmed(160), time: answer.net, precision: precision(answer.net_precision?.name),
                          status: (answer.status?.name ?? "Unknown").trimmed(60), statusMeaning: (answer.status?.description ?? "").trimmed(400),
                          rocket: (answer.rocket?.configuration?.full_name ?? "Unknown rocket").trimmed(80), operatorName: (answer.launch_service_provider?.name ?? "").trimmed(120),
                          mission: mission?.name?.trimmed(120), purpose: mission?.description?.trimmed(1_500), orbit: mission?.orbit?.name?.trimmed(60),
                          pad: (answer.pad?.name ?? "").trimmed(120), site: (answer.pad?.location?.name ?? "").trimmed(160), updated: answer.last_updated)
        }
        .sorted { $0.time < $1.time }
    }

    private static func precision(_ name: String?) -> Launch.Precision {
        switch name {
        case "Second": .second
        case "Minute": .minute
        case "Hour": .hour
        case "Day": .day
        case "Month": .month
        default: .vague((name ?? "Unknown").trimmed(40))
        }
    }

    private struct Answer: Decodable {
        struct Named: Decodable { var name: String?, description: String? }
        struct Rocket: Decodable { struct Configuration: Decodable { var full_name: String? }; var configuration: Configuration? }
        struct Mission: Decodable { var name: String?, description: String?, orbit: Named? }
        struct Pad: Decodable { var name: String?, location: Named? }
        var id: String, name: String, net: Date, last_updated: Date?
        var net_precision: Named?, status: Named?, launch_service_provider: Named?, rocket: Rocket?, mission: Mission?, pad: Pad?
    }

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    struct Page<Item: Decodable>: Decodable { var results: [Lenient<Item>] }
    /// One damaged entry must not hide all others.
    struct Lenient<Item: Decodable>: Decodable {
        var value: Item?
        init(from decoder: any Decoder) throws { value = try? Item(from: decoder) }
    }
}

/// Someone who is in space.
public struct CrewMember: Identifiable, Sendable, Equatable {
    public var id: Int
    public var name: String, agency: String, country: String
    /// The start of the current flight.
    public var since: Date?
}

public enum SpaceCrew {
    public static let request = DownloadRequest(
        provider: .launchLibrary, key: "crew", url: URL(string: "https://ll.thespacedevs.com/2.3.0/astronauts/?in_space=true&mode=normal&limit=50")!, interval: 21_600) { _ = try read($0) }

    /// The source also counts Laika, the dog of 1957, and the doll in the car that SpaceX launched.
    public static func read(_ data: Data) throws -> [CrewMember] {
        try LaunchSchedule.decoder.decode(LaunchSchedule.Page<Answer>.self, from: data).results.compactMap(\.value)
            .filter { $0.in_space && $0.type?.name != "Non-Human" && $0.status?.name == "Active" && $0.name != "Starman" }
            .map { CrewMember(id: $0.id, name: $0.name.trimmed(80), agency: ($0.agency?.name ?? "").trimmed(120), country: ($0.nationality?.first?.name ?? "").trimmed(60), since: $0.last_flight) }
            .sorted { ($0.since ?? .distantPast, $0.name) < ($1.since ?? .distantPast, $1.name) }
    }

    private struct Answer: Decodable {
        struct Named: Decodable { var name: String? }
        var id: Int, name: String, in_space: Bool, last_flight: Date?
        var type: Named?, status: Named?, agency: Named?, nationality: [Named]?
    }
}

extension String {
    /// Downloaded text is shown, never interpreted. Control characters are dropped and the length is limited.
    func trimmed(_ length: Int) -> String {
        String(String.UnicodeScalarView(unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? " " : $0 }).prefix(length)).trimmingCharacters(in: .whitespaces)
    }
}
