import CosmosCore
import Foundation

public struct SettingsRepository: SettingsStore {
    private enum Key: String { case appearance, reopensLastSection, lastSection, location, mapOptions, knownOptions, skyOptions, flightControls, usesInternet, loadsSurveyDetail, landscape, skyDarkness, playsMusic, musicVolume }

    private let database: SQLiteDatabase

    public init(database: SQLiteDatabase) { self.database = database }

    /// Missing or unrecognised values fall back to their defaults, one by one.
    public func load() async throws -> AppSettings {
        let rows = try await database.run("SELECT key, value FROM setting")
        let stored = Dictionary(rows.compactMap { row -> (String, String)? in
            guard let key = row["key"]?.textValue, let value = row["value"]?.textValue else { return nil }
            return (key, value)
        }, uniquingKeysWith: { _, last in last })

        // Options that did not exist when the settings were saved start as they do for a new user, not switched off.
        // The first two versions of the map did not save which options they knew.
        func options(_ key: Key) -> SkyOptions? { stored[key.rawValue].flatMap { Int($0) }.map(SkyOptions.init(rawValue:)) }

        let defaults = AppSettings()
        let saved = options(.mapOptions) ?? options(.skyOptions)
        let known = options(.knownOptions) ?? SkyOptions(rawValue: options(.mapOptions) != nil ? (1 << 10) - 1 : (1 << 7) - 1)
        return AppSettings(
            appearance: stored[Key.appearance.rawValue].flatMap(AppSettings.Appearance.init) ?? defaults.appearance,
            reopensLastSection: stored[Key.reopensLastSection.rawValue].flatMap(Bool.init) ?? defaults.reopensLastSection,
            lastSection: stored[Key.lastSection.rawValue].flatMap(AppSection.init) ?? defaults.lastSection,
            location: stored[Key.location.rawValue].flatMap(LocationPreference.init(storedText:)) ?? defaults.location,
            skyOptions: saved?.union(defaults.skyOptions.subtracting(known)) ?? defaults.skyOptions,
            flightControls: stored[Key.flightControls.rawValue].flatMap(FlightControls.init(storedText:)) ?? defaults.flightControls,
            usesInternet: stored[Key.usesInternet.rawValue].flatMap(Bool.init) ?? defaults.usesInternet,
            // Somebody who had switched the internet off before this existed meant this as well.
            loadsSurveyDetail: (stored[Key.loadsSurveyDetail.rawValue] ?? stored[Key.usesInternet.rawValue]).flatMap(Bool.init) ?? defaults.loadsSurveyDetail,
            landscape: stored[Key.landscape.rawValue].flatMap(Landscape.init) ?? defaults.landscape,
            skyDarkness: stored[Key.skyDarkness.rawValue].flatMap(SkyDarkness.init) ?? defaults.skyDarkness,
            playsMusic: stored[Key.playsMusic.rawValue].flatMap(Bool.init) ?? defaults.playsMusic,
            musicVolume: stored[Key.musicVolume.rawValue].flatMap(Double.init).flatMap { (0...1).contains($0) ? $0 : nil } ?? defaults.musicVolume
        )
    }

    public func save(_ settings: AppSettings) async throws {
        let values: [(Key, String)] = [
            (.appearance, settings.appearance.rawValue),
            (.reopensLastSection, String(settings.reopensLastSection)),
            (.lastSection, settings.lastSection.rawValue),
            (.location, settings.location.storedText),
            (.mapOptions, String(settings.skyOptions.rawValue)),
            (.knownOptions, String(SkyOptions.all.rawValue)),
            (.flightControls, settings.flightControls.storedText),
            (.usesInternet, String(settings.usesInternet)),
            (.loadsSurveyDetail, String(settings.loadsSurveyDetail)),
            (.landscape, settings.landscape.rawValue),
            (.skyDarkness, settings.skyDarkness.rawValue),
            (.playsMusic, String(settings.playsMusic)),
            (.musicVolume, String(settings.musicVolume)),
        ]
        try await database.runAtomically(values.map { key, value in
            ("INSERT INTO setting (key, value) VALUES (?, ?) ON CONFLICT (key) DO UPDATE SET value = excluded.value",
             [.text(key.rawValue), .text(value)])
        })
    }
}

private extension LocationPreference {
    /// "unset", "current" or "manual latitude longitude elevation", then a time zone name if one was chosen.
    var storedText: String {
        switch self {
        case .unset: "unset"
        case .current: "current"
        case .manual(let place, let zone):
            "manual \(place.latitude) \(place.longitude) \(place.elevation)" + (zone.map { " \($0.identifier)" } ?? "")
        }
    }

    init?(storedText: String) {
        let parts = storedText.split(separator: " ")
        switch (parts.first, parts.count) {
        case ("unset", 1): self = .unset
        case ("current", 1): self = .current
        case ("manual", 4...5):
            let numbers = parts[1...3].compactMap { Double($0) }
            guard numbers.count == 3, let place = GeographicLocation(latitude: numbers[0], longitude: numbers[1], elevation: numbers[2]) else { return nil }
            // A zone this version of macOS does not know falls back to the Mac's own.
            self = .manual(place, parts.count == 5 ? TimeZone(identifier: String(parts[4])) : nil)
        default: return nil
        }
    }
}
