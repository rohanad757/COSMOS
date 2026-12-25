import CosmosAstronomy
import CosmosCore
import CosmosMissions
import CosmosOrbits
import Foundation
import Observation

/// How fresh some downloaded data are, and what went wrong.
struct DataStatus: Equatable {
    var fetched: Date?
    var problem: String?
    var isLoading = false

    mutating func update(_ download: Download) { (fetched, problem, isLoading) = (download.fetched, download.problem, false) }
}

/// Everything in Space Missions. Downloads happen only while the section is open.
@MainActor @Observable final class MissionsModel {
    enum Page: String, CaseIterable, Identifiable {
        case satellites = "Satellites", passes = "Passes", deepSpace = "Deep Space", launches = "Launches", people = "People"
        var id: Self { self }
    }

    var page = Page.satellites
    var group = SatelliteGroup.brightest { didSet { if group != oldValue { showSatellites() } } }

    let tracker: TrackerModel, passes: PassesModel, probes: ProbesModel
    private(set) var orbitStatus = DataStatus()
    private(set) var launchStatus = DataStatus()
    private(set) var crewStatus = DataStatus()
    private(set) var probeStatus = DataStatus()
    private(set) var networkStatus = DataStatus()
    private(set) var launches: [Launch] = []
    private(set) var crew: [CrewMember] = []
    private(set) var network: DeepSpaceNetworkStatus?
    private(set) var sets: [SatelliteGroup: [SGP4]] = [:]
    /// Rows of the open list that COSMOS could not use.
    private(set) var skipped: [SatelliteGroup: Int] = [:]

    @ObservationIgnored private let downloader: Downloader
    @ObservationIgnored private var fetched: [SatelliteGroup: Date] = [:]

    init(engine: AstronomyEngine, catalogue: StarCatalogue, downloader: Downloader) {
        self.downloader = downloader
        tracker = TrackerModel(engine: engine)
        passes = PassesModel(engine: engine, catalogue: catalogue)
        probes = ProbesModel(engine: engine)
    }

    /// Keeps the data of the open page fresh until cancelled. The downloader decides whether anything is really requested.
    func keepFresh(_ page: Page, usesInternet: Bool) async {
        await downloader.setAllowed(usesInternet)
        while !Task.isCancelled {
            switch page {
            case .satellites:
                await load(.stations)
                await load(group)
            case .passes:
                await load(.stations)
                await load(.brightest)
            case .deepSpace:
                async let antennas: Void = loadNetwork()
                await loadProbes()
                await antennas
            case .launches: await loadLaunches()
            case .people: await loadCrew()
            }
            try? await Task.sleep(for: .seconds(page == .deepSpace ? 60 : 300))
        }
    }

    // MARK: Satellites

    private struct Loaded: Sendable { var satellites: [SGP4], skipped: Int }

    @concurrent private static func satellites(from data: Data) async -> Loaded? {
        guard let file = try? ElementsFile.read(data) else { return nil }
        let usable = file.elements.compactMap { try? SGP4($0) }
        return Loaded(satellites: usable, skipped: file.skipped + file.elements.count - usable.count)
    }

    private func load(_ group: SatelliteGroup) async {
        // What is stored appears at once; the network may take a while.
        if sets[group] == nil { await use(await downloader.stored(group.request.key), for: group) }
        orbitStatus.isLoading = true
        let download = await downloader.get(group.request)
        guard !Task.isCancelled else { orbitStatus.isLoading = false; return }
        await use(download, for: group)
        orbitStatus.problem = download.problem
        orbitStatus.isLoading = false
    }

    private func use(_ download: Download, for group: SatelliteGroup) async {
        guard let body = download.body, let date = download.fetched, fetched[group] != date, let loaded = await Self.satellites(from: body) else { return }
        fetched[group] = date
        sets[group] = loaded.satellites
        skipped[group] = loaded.skipped
        if group == .stations || group == self.group { showSatellites() }
    }

    private func showSatellites() {
        var seen: Set<Int> = []
        // The newest data for a satellite win.
        let lists = [SatelliteGroup.stations, group].sorted { fetched[$0] ?? .distantPast > fetched[$1] ?? .distantPast }
        let all = (group == .stations ? [.stations] : lists).flatMap { sets[$0] ?? [] }.filter { seen.insert($0.elements.catalogueNumber).inserted }
        tracker.setSatellites(all)
        orbitStatus.fetched = [SatelliteGroup.stations, group].compactMap { fetched[$0] }.min()
    }

    /// The satellites whose passes are asked for.
    var satellitesForPasses: [SGP4] {
        switch passes.subject {
        // Ships that are docked fly the same way.
        case .stations: (sets[.stations] ?? []).filter { TrackerModel.stations.contains($0.elements.catalogueNumber) }
        case .brightest: sets[.brightest] ?? []
        case .selection: tracker.selection.flatMap { tracker.swarm[$0] }.map { [$0] } ?? []
        }
    }

    /// Changes when passes must be searched again.
    var passKey: [AnyHashable] {
        [passes.subject, passes.showsAll, fetched[.stations], fetched[.brightest], passes.subject == .selection ? tracker.selection : nil]
    }

    func show(_ satellite: Int, at date: Date? = nil) {
        if tracker.swarm[satellite] == nil, let holder = SatelliteGroup.allCases.first(where: { sets[$0]?.contains { $0.elements.catalogueNumber == satellite } == true }) { group = holder }
        tracker.select(satellite)
        if let date { tracker.setDate(date) }
        tracker.setViewpoint(.follow)
        page = .satellites
    }

    // MARK: Launches and people

    private func loadLaunches() async {
        launchStatus.isLoading = true
        let download = await downloader.get(LaunchSchedule.request)
        launchStatus.update(download)
        if let body = download.body, let read = try? LaunchSchedule.read(body) { launches = read }
    }

    private func loadCrew() async {
        crewStatus.isLoading = true
        let download = await downloader.get(SpaceCrew.request)
        crewStatus.update(download)
        if let body = download.body, let read = try? SpaceCrew.read(body) { crew = read }
    }

    // MARK: Deep space

    private func loadNetwork() async {
        networkStatus.isLoading = true
        let download = await downloader.get(DeepSpaceNetworkStatus.request)
        networkStatus.update(download)
        // Contacts change within minutes, so an old status says nothing about now.
        network = download.body.flatMap { try? DeepSpaceNetworkStatus($0) }.flatMap { status in status.isCurrent(at: .now) ? status : nil }
    }

    private func loadProbes() async {
        probeStatus.isLoading = true
        var problem: String?, oldest: Date?
        for probe in Probe.all {
            if Task.isCancelled { break }
            var request = probe.request(on: .now), download = await downloader.get(request)
            if let body = download.body, let end = Self.end(of: body) {
                request = probe.request(on: .now, end: end)
                download = await downloader.get(request)
            }
            if let body = download.body, let trajectory = try? Trajectory(body) { await probes.setTrajectory(trajectory, for: probe) }
            problem = problem ?? download.problem
            if let date = download.fetched { oldest = min(oldest ?? date, date) }
        }
        probeStatus = DataStatus(fetched: oldest, problem: problem)
    }

    /// The last day of a trajectory that is shorter than asked for.
    private static func end(of answer: Data) -> Date? {
        do { _ = try Trajectory(answer) } catch .endsBefore(let date) { return date } catch {}
        return nil
    }

    // MARK: Settings

    func deleteDownloads() async throws {
        try await downloader.forgetEverything()
        (sets, skipped, fetched, launches, crew, network) = ([:], [:], [:], [], [], nil)
        (orbitStatus, launchStatus, crewStatus, probeStatus, networkStatus) = (.init(), .init(), .init(), .init(), .init())
        tracker.setSatellites([])
        probes.removeTrajectories()
    }
}

extension DeepSpaceNetworkStatus {
    func isCurrent(at now: Date) -> Bool { date.map { abs(now.timeIntervalSince($0)) < 600 } ?? false }
}

extension ProbesModel {
    func removeTrajectories() { clearRoutes(); requestDraw() }
}
