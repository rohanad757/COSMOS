import CosmosCore
import CosmosMissions
import CosmosPersistence
import Foundation
import Testing

/// A folder that is removed when the test ends.
private final class TemporaryFolder {
    let url = FileManager.default.temporaryDirectory.appending(path: "cosmos-tests-\(UUID().uuidString)")
    var database: URL { url.appending(path: "test.sqlite") }
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
}

private let sample = [Migration("CREATE TABLE item (name TEXT NOT NULL UNIQUE, payload ANY) STRICT")]

@Suite struct SQLiteDatabaseTests {
    @Test func everyValueTypeSurvivesARoundTrip() async throws {
        let database = try SQLiteDatabase(.temporary, migrations: sample)
        let values: [SQLValue] = [.null, .integer(.min), .real(149_597_870.7), .text("Å∅\0 star"), .text(""), .blob(Data([0, 255])), .blob(Data())]
        for (index, value) in values.enumerated() {
            try await database.run("INSERT INTO item VALUES (?, ?)", [.text("\(index)"), value])
        }
        let rows = try await database.run("SELECT payload FROM item ORDER BY name")
        #expect(rows.map { $0["payload"] } == values)
    }

    @Test func boundTextIsNeverExecuted() async throws {
        let database = try SQLiteDatabase(.temporary, migrations: sample)
        let hostile = "x'); DROP TABLE item; --"
        try await database.run("INSERT INTO item VALUES (?, NULL)", [.text(hostile)])
        #expect(try await database.run("SELECT name FROM item") == [["name": .text(hostile)]])
    }

    @Test func wrongParameterCountIsRejected() async throws {
        let database = try SQLiteDatabase(.temporary, migrations: sample)
        await #expect(throws: SQLiteError.self) { try await database.run("INSERT INTO item VALUES (?, ?)", [.null]) }
    }

    @Test func failedBatchLeavesNothingBehind() async throws {
        let database = try SQLiteDatabase(.temporary, migrations: sample)
        let insert = "INSERT INTO item VALUES (?, NULL)"
        await #expect(throws: SQLiteError.self) {
            try await database.runAtomically([(insert, [.text("a")]), (insert, [.text("a")])])
        }
        #expect(try await database.run("SELECT * FROM item").isEmpty)
    }
}

@Suite struct MigrationTests {
    @Test func upgradesInPlaceAndKeepsData() async throws {
        let folder = try TemporaryFolder()
        let old = try SQLiteDatabase(.file(folder.database), migrations: sample)
        try await old.run("INSERT INTO item VALUES ('kept', NULL)")

        let upgraded = try SQLiteDatabase(.file(folder.database), migrations: sample + [Migration("ALTER TABLE item ADD COLUMN note TEXT")])
        #expect(try await upgraded.run("SELECT name, note FROM item") == [["name": .text("kept"), "note": .null]])
    }

    @Test func failedMigrationRollsBackCompletely() async throws {
        let folder = try TemporaryFolder()
        let broken = sample + [Migration("CREATE TABLE extra (id INTEGER) STRICT; NOT SQL")]
        #expect(throws: SQLiteError.self) { try SQLiteDatabase(.file(folder.database), migrations: broken) }

        let database = try SQLiteDatabase(.file(folder.database), migrations: sample)
        #expect(try await database.run("SELECT name FROM sqlite_master WHERE name = 'extra'").isEmpty)
    }

    @Test func refusesADatabaseFromANewerVersion() throws {
        let folder = try TemporaryFolder()
        _ = try SQLiteDatabase(.file(folder.database), migrations: sample + [Migration("CREATE TABLE later (id INTEGER)")])
        #expect(throws: SQLiteError.self) { try SQLiteDatabase(.file(folder.database), migrations: sample) }
    }

    @Test func refusesADamagedFileWithoutChangingIt() throws {
        let folder = try TemporaryFolder()
        let damaged = Data(repeating: 0x41, count: 8_192)
        try damaged.write(to: folder.database)
        #expect(throws: SQLiteError.self) { try SQLiteDatabase(.file(folder.database)) }
        #expect(try Data(contentsOf: folder.database) == damaged)
    }
}

@Suite struct SettingsRepositoryTests {
    @Test func startsWithDefaults() async throws {
        let repository = SettingsRepository(database: try SQLiteDatabase(.temporary))
        #expect(try await repository.load() == AppSettings())
    }

    @Test func savedSettingsSurviveReopening() async throws {
        let folder = try TemporaryFolder()
        var controls = FlightControls.standard
        controls.assign(.option, to: .up)
        let settings = try AppSettings(appearance: .system, reopensLastSection: false, lastSection: .observatory,
                                   location: .manual(#require(GeographicLocation(latitude: -24.6272, longitude: -70.4045, elevation: 2_635)), TimeZone(identifier: "America/Santiago")),
                                   skyOptions: [.equatorialGrid, .frameRate], flightControls: controls, playsMusic: false, musicVolume: 0.35)
        try await SettingsRepository(database: SQLiteDatabase(.file(folder.database))).save(settings)
        #expect(try await SettingsRepository(database: SQLiteDatabase(.file(folder.database))).load() == settings)
    }

    /// The first build with a sky map had no constellations. Its users get them, and keep their other choices.
    @Test func optionsSavedBeforeConstellationsExisted() async throws {
        let database = try SQLiteDatabase(.temporary)
        try await database.run("INSERT INTO setting VALUES ('skyOptions', '9')")
        let repository = SettingsRepository(database: database)
        var settings = try await repository.load()
        #expect(settings.skyOptions == [.ground, .starNames, .constellationLines, .constellationNames, .deepSky, .orbits, .skySurvey, .longExposure, .milkyWay, .atmosphere, .twinkling, .satellites])
        settings.skyOptions = [.ground]
        try await repository.save(settings)
        #expect(try await repository.load().skyOptions == [.ground])
    }

    /// The second build had constellations but no galaxies, and did not save which options it knew.
    @Test func newOptionsAppearButSwitchedOffOnesStayOff() async throws {
        let database = try SQLiteDatabase(.temporary)
        try await database.run("INSERT INTO setting VALUES ('mapOptions', '1'), ('skyOptions', '15')")
        let repository = SettingsRepository(database: database)
        var settings = try await repository.load()
        #expect(settings.skyOptions == [.ground, .deepSky, .orbits, .skySurvey, .longExposure, .milkyWay, .atmosphere, .twinkling, .satellites])
        settings.skyOptions = [.ground]
        try await repository.save(settings)
        #expect(try await repository.load().skyOptions == [.ground])
    }

    /// Earlier builds saved no time zone, and macOS can retire a zone name.
    @Test(arguments: ["manual 10.5 -20.25 30.0", "manual 10.5 -20.25 30.0 Mars/Olympus_Mons"])
    func locationsWithoutAKnownTimeZoneStillLoad(text: String) async throws {
        let database = try SQLiteDatabase(.temporary)
        try await database.run("INSERT INTO setting VALUES ('location', ?)", [.text(text)])
        let place = try #require(GeographicLocation(latitude: 10.5, longitude: -20.25, elevation: 30))
        #expect(try await SettingsRepository(database: database).load().location == .manual(place, nil))
    }

    @Test func unknownValuesFallBackIndividually() async throws {
        let database = try SQLiteDatabase(.temporary)
        try await database.run("INSERT INTO setting VALUES ('appearance', 'sepia'), ('lastSection', 'liveUniverse'), ('location', 'manual 95 0 0')")
        #expect(try await SettingsRepository(database: database).load() == AppSettings(lastSection: .liveUniverse))
    }
}

struct DownloadRepositoryTests {
    @Test func downloadsSurviveAndCanBeDeleted() async throws {
        let repository = DownloadRepository(database: try SQLiteDatabase(.temporary))
        #expect(try await repository.download(for: "a") == nil)
        var record = DownloadRecord(key: "a", body: Data([1, 0, 2]), fetched: Date(timeIntervalSince1970: 1_798_200_000.25), notBefore: Date(timeIntervalSince1970: 1_798_300_000))
        try await repository.save(record)
        #expect(try await repository.download(for: "a") == record)
        try await repository.removeAllDownloads()
        record.body = nil
        record.fetched = nil
        #expect(try await repository.download(for: "a") == record)
    }
}
