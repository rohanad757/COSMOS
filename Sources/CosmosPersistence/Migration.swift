/// One schema step. The list is append-only: never edit or reorder a migration that has shipped.
public struct Migration: Sendable {
    public let sql: String

    public init(_ sql: String) { self.sql = sql }

    public static let all: [Migration] = [
        Migration("""
            CREATE TABLE setting (
                key   TEXT PRIMARY KEY NOT NULL,
                value TEXT NOT NULL
            ) STRICT;
            """),
        Migration("""
            CREATE TABLE download (
                key        TEXT PRIMARY KEY NOT NULL,
                body       BLOB,
                fetched    REAL,
                not_before REAL
            ) STRICT;
            """),
    ]
}
