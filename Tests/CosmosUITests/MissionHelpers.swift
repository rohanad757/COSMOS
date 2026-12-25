import CosmosMissions
import CosmosOrbits
@testable import CosmosUI
import Foundation

actor MemoryDownloads: DownloadStore {
    var records: [String: DownloadRecord] = [:]
    init(_ records: [DownloadRecord] = []) { self.records = Dictionary(uniqueKeysWithValues: records.map { ($0.key, $0) }) }
    func download(for key: String) -> DownloadRecord? { records[key] }
    func save(_ record: DownloadRecord) { records[record.key] = record }
    func removeAllDownloads() { records = [:] }
}

/// Tests never use the real internet.
struct NoInternet: Transport {
    func fetch(_ url: URL, limit: Int) async throws -> (status: Int, retryAfter: TimeInterval?, body: Data) { throw URLError(.notConnectedToInternet) }
}

/// Orbits as Space Missions saves them, for 24 and 25 December 2026.
enum SavedOrbits {
    static func file(_ name: String) throws -> Data {
        try Data(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../CosmosMissionsTests/Fixtures/\(name)").standardized)
    }

    static func records() throws -> [DownloadRecord] {
        let date = Date(timeIntervalSince1970: 1_798_200_000)
        return [DownloadRecord(key: SatelliteGroup.stations.request.key, body: try file("stations.csv"), fetched: date),
                DownloadRecord(key: SatelliteGroup.brightest.request.key, body: try file("visual.csv"), fetched: date)]
    }

    static let satellites = Result {
        var seen: Set<Int> = []
        return try (ElementsFile.read(file("stations.csv")).elements.filter { TrackerModel.stations.contains($0.catalogueNumber) } + ElementsFile.read(file("visual.csv")).elements)
            .filter { seen.insert($0.catalogueNumber).inserted }.compactMap { try? SGP4($0) }
    }
}
