import Foundation

/// Where the user wants the sky calculated for.
public enum LocationPreference: Equatable, Sendable {
    case unset
    case current
    /// A nil time zone means the Mac's own.
    case manual(GeographicLocation, TimeZone?)
}

public struct AppSettings: Equatable, Sendable {
    public enum Appearance: String, CaseIterable, Identifiable, Sendable {
        case dark, system
        public var id: Self { self }
        public var label: String { self == .dark ? "Dark" : "Match macOS" }
    }

    public var appearance: Appearance
    public var reopensLastSection: Bool
    public var lastSection: AppSection
    public var location: LocationPreference
    public var skyOptions: SkyOptions
    public var landscape: Landscape
    public var skyDarkness: SkyDarkness
    public var flightControls: FlightControls
    /// Whether Space Missions may download orbits, launches and spacecraft paths.
    public var usesInternet: Bool
    /// Whether Live Universe may load sharper images of the part of the sky that is shown.
    public var loadsSurveyDetail: Bool

    public init(appearance: Appearance = .dark, reopensLastSection: Bool = true, lastSection: AppSection = .overview,
                location: LocationPreference = .unset, skyOptions: SkyOptions = .standard, flightControls: FlightControls = .standard, usesInternet: Bool = true, loadsSurveyDetail: Bool = true,
                landscape: Landscape = .hilltop, skyDarkness: SkyDarkness = .countryside) {
        self.appearance = appearance
        self.reopensLastSection = reopensLastSection
        self.lastSection = lastSection
        self.location = location
        self.skyOptions = skyOptions
        self.flightControls = flightControls
        self.usesInternet = usesInternet
        self.loadsSurveyDetail = loadsSurveyDetail
        self.landscape = landscape
        self.skyDarkness = skyDarkness
    }
}

public protocol SettingsStore: Sendable {
    func load() async throws -> AppSettings
    func save(_ settings: AppSettings) async throws
}
