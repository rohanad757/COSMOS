import CosmosMissions
import Foundation

/// Keeps downloaded data for use without internet. Dates are seconds since 1970.
public struct DownloadRepository: DownloadStore {
    private let database: SQLiteDatabase

    public init(database: SQLiteDatabase) { self.database = database }

    public func download(for key: String) async throws -> DownloadRecord? {
        guard let row = try await database.run("SELECT body, fetched, not_before FROM download WHERE key = ?", [.text(key)]).first else { return nil }
        func date(_ name: String) -> Date? { if case .real(let seconds) = row[name] { Date(timeIntervalSince1970: seconds) } else { nil } }
        var body: Data?
        if case .blob(let data) = row["body"] { body = data }
        return DownloadRecord(key: key, body: body, fetched: date("fetched"), notBefore: date("not_before"))
    }

    public func save(_ record: DownloadRecord) async throws {
        func value(_ date: Date?) -> SQLValue { date.map { .real($0.timeIntervalSince1970) } ?? .null }
        try await database.run("""
            INSERT INTO download (key, body, fetched, not_before) VALUES (?, ?, ?, ?)
            ON CONFLICT (key) DO UPDATE SET body = excluded.body, fetched = excluded.fetched, not_before = excluded.not_before
            """, [.text(record.key), record.body.map { .blob($0) } ?? .null, value(record.fetched), value(record.notBefore)])
    }

    /// The waiting times stay, because the providers' rules still count.
    public func removeAllDownloads() async throws { try await database.run("UPDATE download SET body = NULL, fetched = NULL") }
}
