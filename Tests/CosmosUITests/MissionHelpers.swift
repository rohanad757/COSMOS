import CosmosMissions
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
