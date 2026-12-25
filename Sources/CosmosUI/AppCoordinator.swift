import CosmosAstronomy
import CosmosCore
import CosmosScience
import Observation

/// Owns navigation and settings for the main window.
@MainActor @Observable
public final class AppCoordinator {
    public private(set) var isReady = false
    public private(set) var settings = AppSettings()
    public private(set) var section = AppSection.overview
    /// A problem the user should know about, such as settings that cannot be saved.
    public private(set) var notice: String?

    public let location: LocationModel
    let music: MusicPlayer
    /// Nil if the planetary ephemeris could not be opened.
    public private(set) var astronomy: AstronomyEngine?

    /// Nil if the star catalogue could not be opened.
    public private(set) var stars: StarCatalogue?

    /// Nil if the planets or stars could not be opened.
    private(set) var skyMap: SkyMapModel?
    private(set) var solarSystem: SolarSystemModel?

    /// Nil if the planets or stars could not be opened.
    private(set) var missions: MissionsModel?

    /// The open page of Cosmic Science, or nil for the list of topics.
    var scienceTopic: ScienceTopic?

    let environment: AppEnvironment
    @ObservationIgnored private var lastSave: Task<Void, Never>?

    public init(environment: AppEnvironment) {
        self.environment = environment
        location = LocationModel(provider: environment.makeLocationProvider())
        music = environment.makeMusicPlayer()
        if case .temporary = environment.storage {
            notice = "COSMOS could not open its database, so changes will be lost when you quit. The existing file was not changed."
        }
    }

    public func start() async {
        guard !isReady else { return }
        do {
            settings = try await environment.settingsStore.load()
            if settings.reopensLastSection { section = settings.lastSection }
        } catch {
            notice = "Your settings could not be read, so the defaults are in use. \(error)"
        }
        do {
            astronomy = try await Self.load(environment.ephemeris)
        } catch {
            notice = "Planet positions are unavailable because their data could not be opened. \(error)"
        }
        do {
            stars = try await Self.load(environment.starCatalogue)
        } catch {
            notice = "Stars are unavailable because the catalogue could not be opened. \(error)"
        }
        var constellations: ConstellationCatalogue?
        do {
            let loaded = try await Self.load(environment.constellations)
            stars = stars?.named(loaded.starNames)
            constellations = loaded
        } catch {
            notice = "Constellations and star names are unavailable because their data could not be opened. \(error)"
        }
        var deepSky: DeepSkyCatalogue?
        do {
            deepSky = try await Self.load(environment.deepSky)
        } catch {
            notice = "Galaxies, nebulae and star clusters are unavailable because their data could not be opened. \(error)"
        }
        location.apply(settings.location)
        if let astronomy, let stars {
            let extra = await SkyScenery.load(environment)
            if let problem = extra.problem { notice = "Parts of the sky map are missing. \(problem)" }
            // Shared, so that the sky map shows the orbits that Space Missions has saved.
            let downloader = environment.makeDownloader()
            let model = SkyMapModel(engine: astronomy, catalogue: stars, constellations: constellations, deepSky: deepSky,
                                    scenery: extra.scenery, surveyDetail: environment.makeTileDownloader(), orbits: downloader, place: location.place)
            skyMap = model
            // Takes a moment, during which the map can already be used.
            Task { model.atmosphere = await Self.atmosphere() }
            solarSystem = SolarSystemModel(engine: astronomy, catalogue: stars)
            missions = MissionsModel(engine: astronomy, catalogue: stars, downloader: downloader)
        }
        music.load()
        isReady = true
        refreshMusic()
    }

    /// Decided here and not by a view, because SwiftUI also builds views that are never shown.
    private func refreshMusic() {
        music.set(wanted: isReady && section == .liveUniverse && settings.playsMusic, volume: settings.musicVolume)
    }

    @concurrent private static func atmosphere() async -> SkyAtmosphere { .shared }

    /// Decoding the data files takes a moment, so it stays off the main thread.
    @concurrent private static func load<Value: Sendable>(_ read: @Sendable () throws -> Value) async throws -> Value {
        try read()
    }

    public func open(_ section: AppSection) {
        guard isReady, section != self.section else { return }
        self.section = section
        refreshMusic()
        update { $0.lastSection = section }
    }

    public func update(_ change: (inout AppSettings) -> Void) {
        var changed = settings
        change(&changed)
        guard changed != settings else { return }
        settings = changed
        refreshMusic()
        save(changed)
    }

    public func setLocation(_ preference: LocationPreference) {
        location.apply(preference)
        update { $0.location = preference }
    }

    public func dismissNotice() { notice = nil }

    /// Waits for every save requested so far.
    public func finishSaving() async { await lastSave?.value }

    /// Saves run one after another, so an older value can never overwrite a newer one.
    private func save(_ settings: AppSettings) {
        lastSave = Task { [previous = lastSave, store = environment.settingsStore] in
            await previous?.value
            do { try await store.save(settings) } catch { notice = "Your settings could not be saved. \(error)" }
        }
    }
}
