import Foundation
import SQLite3

public struct DispatchHistoryEntry: Identifiable {
    public let id: UUID
    public let startedAt: Date
    public let body: String
    public let channels: [PlatformID]

    public init(id: UUID, startedAt: Date, body: String, channels: [PlatformID]) {
        self.id = id
        self.startedAt = startedAt
        self.body = body
        self.channels = channels
    }
}

@MainActor
public final class DispatchHistoryStore {
    private let db: OpaquePointer
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(url: URL? = nil) throws {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let file = url ?? base.appendingPathComponent("Inkpost/History.sqlite")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var handle: OpaquePointer?
        guard sqlite3_open(file.path, &handle) == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "Unable to open database"
            sqlite3_close(handle)
            throw StoreError(message: message)
        }
        db = handle
        try withStatement("""
            CREATE TABLE IF NOT EXISTS dispatch_history (
                id TEXT PRIMARY KEY NOT NULL,
                started_at REAL NOT NULL,
                body BLOB NOT NULL,
                channels TEXT NOT NULL
            )
            """) { try check(sqlite3_step($0), expected: SQLITE_DONE) }
        try withStatement("""
            CREATE INDEX IF NOT EXISTS dispatch_history_time ON dispatch_history(started_at DESC, id DESC)
            """) { try check(sqlite3_step($0), expected: SQLITE_DONE) }
    }

    deinit { sqlite3_close(db) }

    public func save(_ entry: DispatchHistoryEntry) throws {
        try withStatement("INSERT INTO dispatch_history VALUES (?, ?, ?, ?)") { statement in
            try check(sqlite3_bind_text(statement, 1, entry.id.uuidString, -1, Self.transient))
            try check(sqlite3_bind_double(statement, 2, entry.startedAt.timeIntervalSince1970))
            let bytes = Array(entry.body.utf8)
            if bytes.isEmpty {
                try check(sqlite3_bind_zeroblob(statement, 3, 0))
            } else {
                try check(sqlite3_bind_blob(statement, 3, bytes, Int32(bytes.count), Self.transient))
            }
            try check(sqlite3_bind_text(statement, 4, entry.channels.map(\.rawValue).joined(separator: ","), -1, Self.transient))
            try check(sqlite3_step(statement), expected: SQLITE_DONE)
        }
    }

    public func count(from start: Date, to end: Date) throws -> Int {
        try withStatement("SELECT count(*) FROM dispatch_history WHERE started_at >= ? AND started_at < ?") {
            try bindRange($0, from: start, to: end)
            try check(sqlite3_step($0), expected: SQLITE_ROW)
            return Int(sqlite3_column_int64($0, 0))
        }
    }

    public func entries(from start: Date, to end: Date, offset: Int, limit: Int) throws -> [DispatchHistoryEntry] {
        try withStatement("""
            SELECT id, started_at, body, channels FROM dispatch_history
            WHERE started_at >= ? AND started_at < ?
            ORDER BY started_at DESC, id DESC LIMIT ? OFFSET ?
            """) { statement in
            try bindRange(statement, from: start, to: end)
            try check(sqlite3_bind_int64(statement, 3, Int64(limit)))
            try check(sqlite3_bind_int64(statement, 4, Int64(offset)))
            var entries: [DispatchHistoryEntry] = []
            while true {
                let result = sqlite3_step(statement)
                if result == SQLITE_DONE { return entries }
                try check(result, expected: SQLITE_ROW)
                guard let id = UUID(uuidString: String(cString: sqlite3_column_text(statement, 0))) else {
                    throw StoreError(message: "Invalid history record ID")
                }
                let text = sqlite3_column_blob(statement, 2).map {
                    String(decoding: UnsafeRawBufferPointer(start: $0, count: Int(sqlite3_column_bytes(statement, 2))), as: UTF8.self)
                } ?? ""
                let channels = String(cString: sqlite3_column_text(statement, 3)).split(separator: ",")
                    .compactMap { PlatformID(rawValue: String($0)) }
                entries.append(.init(id: id, startedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 1)),
                                     body: text, channels: channels))
            }
        }
    }

    public func earliestDate() throws -> Date? {
        try withStatement("SELECT started_at FROM dispatch_history ORDER BY started_at ASC LIMIT 1") {
            let result = sqlite3_step($0)
            if result == SQLITE_DONE { return nil }
            try check(result, expected: SQLITE_ROW)
            return Date(timeIntervalSince1970: sqlite3_column_double($0, 0))
        }
    }

    private func bindRange(_ statement: OpaquePointer, from start: Date, to end: Date) throws {
        try check(sqlite3_bind_double(statement, 1, start.timeIntervalSince1970))
        try check(sqlite3_bind_double(statement, 2, end.timeIntervalSince1970))
    }

    private func withStatement<T>(_ sql: String, _ action: (OpaquePointer) throws -> T) throws -> T {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        try check(sqlite3_prepare_v2(db, sql, -1, &statement, nil))
        guard let statement else { throw StoreError(message: "Empty statement") }
        return try action(statement)
    }

    private func check(_ result: Int32, expected: Int32 = SQLITE_OK) throws {
        guard result == expected else { throw StoreError(message: String(cString: sqlite3_errmsg(db))) }
    }

    private struct StoreError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
}
