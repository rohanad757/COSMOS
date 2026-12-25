import CosmosAstronomy
import CosmosCore
import CosmosLocation
import CosmosMissions
import CosmosPersistence
@testable import CosmosUI
import Foundation
import Testing

private struct FailingStore: SettingsStore {
    struct Failure: Error {}
    func load() async throws -> AppSettings { throw Failure() }
    func save(_ settings: AppSettings) async throws { throw Failure() }
}

@MainActor private final class FakeLocationProvider: LocationProvider {
    var onEvent: ((LocationEvent) -> Void)?
    private(set) var isRunning = false
    func start() { isRunning = true }
    func stop() { isRunning = false }
}

private let kernel = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "Resources/Ephemeris/de440s.bsp")

private let orientationFile = kernel.deletingLastPathComponent().deletingLastPathComponent().appending(path: "EarthOrientation/finals2000A.all")

private func makeEngine() throws -> AstronomyEngine {
    AstronomyEngine(kernel: try SPKKernel(contentsOf: kernel), earthOrientation: try EarthOrientationTable(contentsOf: orientationFile))
}

private let starFile = kernel.deletingLastPathComponent().deletingLastPathComponent().appending(path: "Stars/hipparcos.stars")
private let constellationFile = kernel.deletingLastPathComponent().deletingLastPathComponent().appending(path: "Constellations/constellations.json")
private let pictureFolder = kernel.deletingLastPathComponent().deletingLastPathComponent().appending(path: "Pictures")
private let deepSkyFile = kernel.deletingLastPathComponent().deletingLastPathComponent().appending(path: "DeepSky/deep-sky.json")

@MainActor @Suite struct AppCoordinatorTests {
    private let provider = FakeLocationProvider()

    private func environment(_ store: any SettingsStore, storage: StorageStatus = .persistent(URL(filePath: "/test"))) -> AppEnvironment {
        AppEnvironment(settingsStore: store, storage: storage, shaderSource: { "" }, skyShaderSource: { "" }, solarSystemShaderSource: { "" }, scienceShaderSource: { "" }, surfaceMap: { URL(filePath: $0) }, spaceFile: { URL(filePath: $0) },
                       ephemeris: { try makeEngine() },
                       starCatalogue: { try StarCatalogue(contentsOf: starFile) },
                       deepStars: { starFile.deletingLastPathComponent().appending(path: "tycho2.deep") },
                       artwork: { constellationFile.deletingLastPathComponent().deletingLastPathComponent().appending(path: "Artwork/\($0)") },
                       landscape: { constellationFile.deletingLastPathComponent().deletingLastPathComponent().appending(path: "Landscapes/\($0)") },
                       constellations: { try ConstellationCatalogue(contentsOf: constellationFile) },
                       deepSky: { try DeepSkyCatalogue(contentsOf: deepSkyFile) },
                       pictures: { try PictureCatalogue(contentsOf: pictureFolder.appending(path: "pictures.json")) },
                       pictureFile: { pictureFolder.appending(path: "\($0).jpg") },
                       sciencePicture: { URL(filePath: $0) },
                       makeLocationProvider: { [provider] in provider },
                       makeDownloader: { Downloader(store: MemoryDownloads(), transport: NoInternet(), isAllowed: false) })
    }

    @Test func reopensTheLastSection() async throws {
        let store = SettingsRepository(database: try SQLiteDatabase(.temporary))
        let first = AppCoordinator(environment: environment(store))
        await first.start()
        for section in AppSection.allCases + [.spaceMissions] { first.open(section) }
        await first.finishSaving()

        let second = AppCoordinator(environment: environment(store))
        await second.start()
        #expect(second.section == .spaceMissions)
    }

    @Test func startsAtOverviewWhenReopeningIsOff() async throws {
        let store = SettingsRepository(database: try SQLiteDatabase(.temporary))
        try await store.save(AppSettings(reopensLastSection: false, lastSection: .observatory))
        let coordinator = AppCoordinator(environment: environment(store))
        await coordinator.start()
        #expect(coordinator.section == .overview)
    }

    @Test func storageFailuresAreReportedAndDoNotBlockTheApp() async {
        let coordinator = AppCoordinator(environment: environment(FailingStore()))
        await coordinator.start()
        #expect(coordinator.isReady)
        #expect(coordinator.notice != nil)

        coordinator.dismissNotice()
        coordinator.open(.liveUniverse)
        await coordinator.finishSaving()
        #expect(coordinator.section == .liveUniverse)
        #expect(coordinator.notice != nil)
    }

    @Test func locationIsNeverRequestedUntilTheUserChoosesIt() async throws {
        let coordinator = AppCoordinator(environment: environment(SettingsRepository(database: try SQLiteDatabase(.temporary))))
        await coordinator.start()
        #expect(!provider.isRunning)
        coordinator.setLocation(.current)
        #expect(provider.isRunning)
        coordinator.setLocation(.unset)
        #expect(!provider.isRunning)
    }

    @Test func newLocationsReplaceOldOnes() async throws {
        let coordinator = AppCoordinator(environment: environment(SettingsRepository(database: try SQLiteDatabase(.temporary))))
        await coordinator.start()
        coordinator.setLocation(.current)
        provider.onEvent?(.access(.allowed))
        for latitude in [10.0, 20.0] {
            let place = try #require(GeographicLocation(latitude: latitude, longitude: 5))
            provider.onEvent?(.fix(LocationFix(location: place, accuracy: 50, date: .now)))
            #expect(coordinator.location.place == place)
        }
    }

    @Test(arguments: [LocationAccess.denied, .restricted])
    func refusedLocationLeavesTheAppWorking(access: LocationAccess) async throws {
        let coordinator = AppCoordinator(environment: environment(SettingsRepository(database: try SQLiteDatabase(.temporary))))
        await coordinator.start()
        coordinator.setLocation(.current)
        provider.onEvent?(.access(.allowed))
        provider.onEvent?(.fix(LocationFix(location: try #require(GeographicLocation(latitude: 1, longitude: 1)), accuracy: 50, date: .now)))
        provider.onEvent?(.access(access))
        #expect(coordinator.location.place == nil)
        #expect(coordinator.location.statusText.contains("nter a location"))

        let manual = try #require(GeographicLocation(latitude: -33.9, longitude: 18.4))
        coordinator.setLocation(.manual(manual, nil))
        #expect(coordinator.location.place == manual)
        #expect(try coordinator.astronomy.map { try $0.positions(at: $0.time(at: .now), from: coordinator.location.place).count } == 10)
    }

    @Test func currentLocationIsNotWrittenToDisk() async throws {
        let database = try SQLiteDatabase(.temporary)
        let coordinator = AppCoordinator(environment: environment(SettingsRepository(database: database)))
        await coordinator.start()
        coordinator.setLocation(.current)
        provider.onEvent?(.access(.allowed))
        provider.onEvent?(.fix(LocationFix(location: try #require(GeographicLocation(latitude: 12.345, longitude: 67.89)), accuracy: 50, date: .now)))
        await coordinator.finishSaving()
        #expect(try await database.run("SELECT value FROM setting WHERE key = 'location'") == [["value": .text("current")]])
    }

    @Test func unopenableDatabaseFallsBackToTemporaryStorage() {
        let (database, status) = AppEnvironment.openDatabase { URL(filePath: "/nonexistent-folder/cosmos.sqlite") }
        #expect(database.location == .temporary)
        guard case .temporary = status else { Issue.record("expected temporary storage"); return }
        #expect(AppCoordinator(environment: environment(FailingStore(), storage: status)).notice != nil)
    }
}

@Test func clockShowsUTCRegardlessOfTheLocalTimeZone() {
    let date = Date(timeIntervalSince1970: 946_728_000)
    #expect(ClockText.utc(date) == "2000-01-01 12:00:00")
    #expect(ClockText.julianDate(date) == "2451545.00000")
}

@Suite struct PositionTextTests {
    @Test func roundingCarriesIntoLargerUnits() {
        #expect(PositionText.rightAscension(359.99999) == "00h 00m 00s")
        #expect(PositionText.rightAscension(83.633) == "05h 34m 32s")
        #expect(PositionText.declination(-0.99999) == "−01° 00′ 00″")
        #expect(PositionText.declination(-0.00001) == "+00° 00′ 00″")
        #expect(PositionText.declination(-5.5) == "−05° 30′ 00″")
    }

    @Test func compassPointsWrapAroundNorth() {
        #expect(PositionText.azimuth(359.7) == "0° N")
        #expect(PositionText.azimuth(134) == "134° SE")
        #expect(PositionText.altitude(-0.04) == "+0.0°")
    }
}

@Test func planetCheckPassesWithTheBundledEphemeris() {
    #expect(SystemCheck.planets { try makeEngine() }.passed)
}

@Suite struct LocationEntryTests {
    private func entry(_ latitude: String, _ longitude: String, _ elevation: String = "", locale: String = "en_GB") -> LocationEntry {
        var entry = LocationEntry(locale: Locale(identifier: locale))
        (entry.latitude, entry.longitude, entry.elevation) = (latitude, longitude, elevation)
        return entry
    }

    @Test func acceptsCoordinatesAsTyped() {
        #expect(entry("51.4779", "-0.0015").location == GeographicLocation(latitude: 51.4779, longitude: -0.0015))
        #expect(entry(" −24.6 ", "-70.4", "2635").location == GeographicLocation(latitude: -24.6, longitude: -70.4, elevation: 2_635))
        #expect(entry("51,4779", "0", locale: "de_DE").location?.latitude == 51.4779)
    }

    @Test func explainsWhatIsWrong() {
        #expect(entry("", "").problem == nil)
        #expect(entry("-", "").problem == nil)
        #expect(entry("95", "0").problem?.contains("Latitude") == true)
        #expect(entry("12,5", "0").problem?.contains("Latitude") == true)
        #expect(entry("0", "200").problem?.contains("Longitude") == true)
        #expect(entry("0", "0", "high").problem?.contains("Elevation") == true)
        #expect(entry("0", "0", "high").location == nil)
        #expect(entry("nan", "0").location == nil)
    }

    @Test(arguments: ["en_GB", "de_DE", "en_IN"])
    func savedLocationsCanBeEditedAgain(locale: String) throws {
        let location = try #require(GeographicLocation(latitude: -24.6272, longitude: -70.4045, elevation: 2_635))
        #expect(LocationEntry(location, locale: Locale(identifier: locale)).location == location)
    }
}

@Suite struct BrightStarTests {
    private let engine = Result { try makeEngine() }
    private let catalogue = Result { try StarCatalogue(contentsOf: starFile) }

    @Test func systemCheckCountsTheStars() {
        #expect(SystemCheck.stars { try catalogue.get() }.passed)
    }

    /// From mid-northern latitudes Polaris never sets and the Southern Cross never rises.
    @Test func onlyRisenStarsAreListed() throws {
        let greenwich = try #require(GeographicLocation(latitude: 51.4779, longitude: 0))
        for hour in 0..<24 {
            let date = Date(timeIntervalSince1970: 1_798_000_000 + Double(hour) * 3_600)
            let up = try BrightStarsPanel.visible(engine.get(), catalogue.get(), at: date, from: greenwich)
            #expect(up.count == 10)
            #expect(up.allSatisfy { $0.horizontal!.refractedAltitude > 0 && $0.star.id != 60_718 })
            #expect(zip(up, up.dropFirst()).allSatisfy { $0.star.magnitude <= $1.star.magnitude })
        }
    }

    @Test func distancesShowOnlyKnownDigits() throws {
        func text(_ id: Int) throws -> String { PositionText.distance(try #require(try catalogue.get().stars.first { $0.id == id })) }
        #expect(try text(32_349).hasPrefix(8.60.formatted(.number.precision(.significantDigits(3))))) // Sirius, 0.4 %
        #expect(try text(71_681).hasPrefix(4.1.formatted())) // Alpha Centauri B, 3 %
        #expect(try text(55_203) == "Uncertain")             // no solution
    }

    @Test func companionTypesAreNotShownAsTheStarsOwn() throws {
        func text(_ id: Int) throws -> String { PositionText.spectralType(try #require(try catalogue.get().stars.first { $0.id == id })) }
        #expect(try text(24_608) == "Uncertain") // Capella, listed as "M1: comp"
        #expect(try text(54_061) == "Uncertain") // Dubhe, listed as "F7V comp"
        #expect(try text(24_436) == "B8Ia")      // Rigel
    }
}

@Test func earthRotationCheckFailsOnceTheDataHasEnded() throws {
    #expect(SystemCheck.earthRotation(makeEngine, on: try Date("2026-12-24T00:00:00Z", strategy: .iso8601)).passed)
    #expect(!SystemCheck.earthRotation(makeEngine, on: try Date("2028-01-02T00:00:00Z", strategy: .iso8601)).passed)
}

@MainActor @Suite struct TimeZoneTests {
    private let finder = Result { try TimeZoneFinder() }

    @Test(arguments: [(51.4779, 0.0, "Europe/London"), (22.6, 88.4, "Asia/Kolkata"), (40.7, -74.0, "America/New_York"),
                      (-33.9, 151.2, "Australia/Sydney"), (35.7, 139.7, "Asia/Tokyo"), (-17.8, 178.9, "Pacific/Fiji")])
    func suggestsTheZoneOfTheNearestCity(latitude: Double, longitude: Double, expected: String) throws {
        let place = try #require(GeographicLocation(latitude: latitude, longitude: longitude))
        #expect(try finder.get().suggestion(for: place, home: .gmt)?.identifier == expected)
    }

    @Test func theMacsOwnZoneIsPreferredWhenItKeepsTheSameTime() throws {
        let finder = try finder.get(), india = try #require(TimeZone(identifier: "Asia/Kolkata"))
        let hyderabad = try #require(GeographicLocation(latitude: 17.4, longitude: 78.5))
        #expect(finder.suggestion(for: hyderabad, home: india) == india)
        // Same offset in winter only, so London must not be replaced.
        let greenwich = try #require(GeographicLocation(latitude: 51.4779, longitude: 0))
        #expect(finder.suggestion(for: greenwich, home: .gmt)?.identifier == "Europe/London")
    }

    @Test func everyZoneInTheListIsUsable() throws {
        let zones = try finder.get().zones
        #expect(zones.count > 400)
        #expect(Set(zones.map(\.identifier)).count == zones.count)
    }

    @Test func aChosenZoneWinsUntilTheCoordinatesChange() throws {
        let finder = try finder.get(), santiago = try #require(TimeZone(identifier: "America/Santiago"))
        var entry = LocationEntry(locale: Locale(identifier: "en_GB"))
        (entry.latitude, entry.longitude) = ("-24.6272", "-70.4045")
        entry.timeZone = santiago
        let place = try #require(entry.location)
        #expect(entry.preference(suggesting: finder) == .manual(place, santiago))
        entry.elevation = "2635"
        #expect(entry.timeZone == santiago)
        entry.latitude = "51.5"
        entry.longitude = "0"
        #expect(entry.timeZone == nil)
        #expect(entry.preference(suggesting: nil) == .manual(try #require(entry.location), nil))
    }

    @Test func localTimesFollowTheEnteredLocation() throws {
        let model = LocationModel(provider: FakeLocationProvider()), kathmandu = try #require(TimeZone(identifier: "Asia/Kathmandu"))
        #expect(model.timeZone == .autoupdatingCurrent)
        model.apply(.manual(try #require(GeographicLocation(latitude: 27.7, longitude: 85.3)), kathmandu))
        #expect(model.timeZone == kathmandu)
        let noonUTC = Date(timeIntervalSince1970: 946_728_000)
        #expect(ClockText.local(noonUTC, in: model.timeZone).contains("5:45") || ClockText.local(noonUTC, in: model.timeZone).contains("17:45"))
        model.apply(.unset)
        #expect(model.timeZone == .autoupdatingCurrent)
    }

    /// The offset follows daylight saving at the shown date, not today's.
    @Test func daylightSavingIsApplied() throws {
        let london = try #require(TimeZone(identifier: "Europe/London"))
        let winter = Date(timeIntervalSince1970: 1_798_000_000), summer = winter.addingTimeInterval(-180 * 86_400)
        #expect(PositionText.zone(london, at: winter) != PositionText.zone(london, at: summer))
    }
}
