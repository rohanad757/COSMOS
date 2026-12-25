import CosmosCore
import CosmosOrbits
import Foundation

/// A list of satellites that CelesTrak keeps.
public enum SatelliteGroup: String, CaseIterable, Identifiable, Sendable {
    case stations = "STATIONS", brightest = "VISUAL", navigation = "GNSS", weather = "WEATHER", science = "SCIENCE", geosynchronous = "GEO", active = "ACTIVE"

    public var id: Self { self }

    public var title: String {
        switch self {
        case .stations: "Space Stations"
        case .brightest: "Brightest Satellites"
        case .navigation: "Navigation"
        case .weather: "Weather"
        case .science: "Science"
        case .geosynchronous: "Geosynchronous"
        case .active: "All Working Satellites"
        }
    }

    public var summary: String {
        switch self {
        case .stations: "The International Space Station, Tiangong and spacecraft docked to them."
        case .brightest: "Those that are easiest to see without a telescope."
        case .navigation: "GPS, Galileo, GLONASS, BeiDou and others."
        case .weather: "Watching clouds, winds and storms."
        case .science: "Telescopes and research satellites, such as Hubble."
        case .geosynchronous: "Turning once a day, mostly for television and communication."
        case .active: "More than ten thousand, most of them for internet access. A larger download."
        }
    }

    public var request: DownloadRequest {
        DownloadRequest(provider: .celesTrak, key: "celestrak " + rawValue, url: URL(string: "https://celestrak.org/NORAD/elements/gp.php?GROUP=\(rawValue)&FORMAT=csv")!,
                        // The provider renews its lists every two hours; for the large one, less often is enough.
                        interval: self == .active ? 43_200 : 14_400, limit: self == .active ? 12_000_000 : 2_000_000) { _ = try ElementsFile.read($0) }
    }
}

public extension DataProvider {
    static let celesTrak = find("celestrak"), launchLibrary = find("launch-library"), horizons = find("horizons"), deepSpaceNetwork = find("dsn")
    private static func find(_ id: String) -> DataProvider { all.first { $0.id == id }! }
}
