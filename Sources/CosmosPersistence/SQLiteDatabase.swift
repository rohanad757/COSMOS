import Foundation
import SQLite3

public enum SQLValue: Equatable, Sendable {
    case null, integer(Int64), real(Double), text(String), blob(Data)

    public var textValue: String? { if case .text(let value) = self { value } else { nil } }
    public var integerValue: Int64? { if case .integer(let value) = self { value } else { nil } }
}

public struct SQLiteError: Error, Equatable, Sendable, CustomStringConvertible {
    public let code: Int32
    public let message: String
    public var description: String { "SQLite error \(code): \(message)" }
}

/// Serialised access to one SQLite database. Values are always bound, never spliced into SQL.
public actor SQLiteDatabase {
    public enum Location: Sendable, Equatable {
        case file(URL)
        case temporary
    }

    public typealias Row = [String: SQLValue]

    /// Owns the C handle so that it closes when the actor goes away.
    private final class Connection: @unchecked Sendable {
        let handle: OpaquePointer
        init(handle: OpaquePointer) { self.handle = handle }
        deinit { sqlite3_close_v2(handle) }
    }

    /// Tells SQLite to copy bound text and blobs, because Swift's buffers do not outlive the call.
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private let connection: Connection
    public nonisolated let location: Location

    public init(_ location: Location, migrations: [Migration] = Migration.all) throws {
        self.location = location
        let path = switch location {
        case .file(let url): url.path(percentEncoded: false)
        case .temporary: ":memory:"
        }
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let status = sqlite3_open_v2(path, &handle, flags, nil)
        guard let handle else { throw SQLiteError(code: status, message: "Could not allocate a connection") }
        let connection = Connection(handle: handle)
        self.connection = connection
        guard status == SQLITE_OK else { throw Self.lastError(handle) }

        sqlite3_busy_timeout(handle, 2_000)
        try Self.runScript(handle, """
            PRAGMA journal_mode = WAL;
            PRAGMA foreign_keys = ON;
            PRAGMA trusted_schema = OFF;
            """)
        try Self.migrate(handle, using: migrations)
    }

    @discardableResult
    public func run(_ sql: String, _ values: [SQLValue] = []) throws -> [Row] {
        try Self.run(connection.handle, sql, values)
    }

    /// Runs every statement, or none of them if one fails.
    public func runAtomically(_ statements: [(sql: String, values: [SQLValue])]) throws {
        let handle = connection.handle
        try Self.inTransaction(handle) {
            for statement in statements { _ = try Self.run(handle, statement.sql, statement.values) }
        }
    }

    // MARK: - Migrations

    private static func migrate(_ handle: OpaquePointer, using migrations: [Migration]) throws {
        let current = try Int(run(handle, "PRAGMA user_version").first?["user_version"]?.integerValue ?? 0)
        guard current <= migrations.count else {
            throw SQLiteError(code: SQLITE_CANTOPEN,
                              message: "Database version \(current) is newer than this app supports (\(migrations.count))")
        }
        for (index, migration) in migrations.enumerated().dropFirst(current) {
            try inTransaction(handle) {
                try runScript(handle, migration.sql)
                // PRAGMA cannot take bound values; this is an integer we computed.
                try runScript(handle, "PRAGMA user_version = \(index + 1)")
            }
        }
    }

    // MARK: - SQLite calls

    private static func inTransaction(_ handle: OpaquePointer, _ body: () throws -> Void) throws {
        try runScript(handle, "BEGIN IMMEDIATE")
        do {
            try body()
            try runScript(handle, "COMMIT")
        } catch {
            try? runScript(handle, "ROLLBACK")
            throw error
        }
    }

    private static func runScript(_ handle: OpaquePointer, _ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw lastError(handle) }
    }

    private static func run(_ handle: OpaquePointer, _ sql: String, _ values: [SQLValue] = []) throws -> [Row] {
        var prepared: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &prepared, nil) == SQLITE_OK, let statement = prepared else {
            throw lastError(handle)
        }
        defer { sqlite3_finalize(statement) }

        guard sqlite3_bind_parameter_count(statement) == values.count else {
            throw SQLiteError(code: SQLITE_RANGE, message: "Statement parameters do not match the supplied values")
        }
        for (offset, value) in values.enumerated() {
            guard bind(value, to: statement, at: Int32(offset + 1)) == SQLITE_OK else { throw lastError(handle) }
        }

        var rows: [Row] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: rows.append(row(statement))
            case SQLITE_DONE: return rows
            default: throw lastError(handle)
            }
        }
    }

    private static func bind(_ value: SQLValue, to statement: OpaquePointer, at index: Int32) -> Int32 {
        switch value {
        case .null: sqlite3_bind_null(statement, index)
        case .integer(let value): sqlite3_bind_int64(statement, index, value)
        case .real(let value): sqlite3_bind_double(statement, index, value)
        case .text(let value): sqlite3_bind_text(statement, index, value, Int32(value.utf8.count), transient)
        case .blob(let value):
            value.isEmpty
                ? sqlite3_bind_zeroblob(statement, index, 0)
                : value.withUnsafeBytes { sqlite3_bind_blob(statement, index, $0.baseAddress, Int32($0.count), transient) }
        }
    }

    private static func row(_ statement: OpaquePointer) -> Row {
        var row: Row = [:]
        for column in 0..<sqlite3_column_count(statement) {
            let name = String(cString: sqlite3_column_name(statement, column))
            row[name] = switch sqlite3_column_type(statement, column) {
            case SQLITE_INTEGER: .integer(sqlite3_column_int64(statement, column))
            case SQLITE_FLOAT: .real(sqlite3_column_double(statement, column))
            case SQLITE_TEXT: .text(String(decoding: bytes(statement, column), as: UTF8.self))
            case SQLITE_BLOB: .blob(bytes(statement, column))
            default: .null
            }
        }
        return row
    }

    private static func bytes(_ statement: OpaquePointer, _ column: Int32) -> Data {
        // The pointer must be fetched before the length; SQLite documents this order as safe.
        guard let pointer = sqlite3_column_blob(statement, column) else { return Data() }
        return Data(bytes: pointer, count: Int(sqlite3_column_bytes(statement, column)))
    }

    private static func lastError(_ handle: OpaquePointer) -> SQLiteError {
        SQLiteError(code: sqlite3_extended_errcode(handle), message: String(cString: sqlite3_errmsg(handle)))
    }
}
