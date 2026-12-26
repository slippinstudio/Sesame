import Foundation
import SQLite3

public struct RawMessage: Equatable, Sendable {
    public let rowID: Int64
    public let text: String
    public let sender: String
    public let date: Date

    public init(rowID: Int64, text: String, sender: String, date: Date) {
        self.rowID = rowID
        self.text = text
        self.sender = sender
        self.date = date
    }
}

public struct MessageFetchBatch: Equatable, Sendable {
    public let messages: [RawMessage]
    public let maxScannedRowID: Int64
    public let hasMore: Bool

    public init(messages: [RawMessage], maxScannedRowID: Int64, hasMore: Bool) {
        self.messages = messages
        self.maxScannedRowID = maxScannedRowID
        self.hasMore = hasMore
    }
}

public enum MessagesDatabaseError: Error, LocalizedError, Sendable {
    case openFailed(path: String, code: Int32, message: String)
    case prepareFailed(message: String)
    case stepFailed(code: Int32, message: String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let path, let code, let message):
            return "Failed to open Messages database at \(path) (code \(code)): \(message)"
        case .prepareFailed(let message):
            return "Failed to prepare SQLite statement: \(message)"
        case .stepFailed(let code, let message):
            return "Failed to step SQLite statement (code \(code)): \(message)"
        }
    }
}

public final class MessagesDatabaseReader: Sendable {
    /// Seconds between Unix epoch (1970-01-01) and Apple Core Data epoch (2001-01-01).
    private static let appleEpochOffset: TimeInterval = 978_307_200

    public let databaseURL: URL

    public init(databaseURL: URL = MessagesDatabaseReader.defaultDatabaseURL) {
        self.databaseURL = databaseURL
    }

    public static var defaultDatabaseURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Messages/chat.db", isDirectory: false)
    }

    public func canOpen() -> Bool {
        guard let db = try? openReadOnly() else { return false }
        sqlite3_close(db)
        return true
    }

    public func latestRowID() throws -> Int64 {
        let db = try openReadOnly()
        defer { sqlite3_close(db) }

        var statement: OpaquePointer?
        let sql = "SELECT COALESCE(MAX(ROWID), 0) FROM message;"
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw MessagesDatabaseError.prepareFailed(message: String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(statement) }

        let stepCode = sqlite3_step(statement)
        guard stepCode == SQLITE_ROW else {
            throw MessagesDatabaseError.stepFailed(
                code: stepCode,
                message: String(cString: sqlite3_errmsg(db))
            )
        }
        return sqlite3_column_int64(statement, 0)
    }

    public func fetchMessages(afterRowID: Int64, limit: Int = 20) throws -> MessageFetchBatch {
        let db = try openReadOnly()
        defer { sqlite3_close(db) }

        let sql = """
        SELECT m.ROWID, m.text, m.attributedBody, COALESCE(h.id, ''), m.date
        FROM message m
        LEFT JOIN handle h ON m.handle_id = h.ROWID
        WHERE m.ROWID > ? AND COALESCE(m.is_from_me, 0) = 0
        ORDER BY m.ROWID ASC
        LIMIT ?;
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw MessagesDatabaseError.prepareFailed(message: String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(statement) }

        let pageSize = max(1, limit)
        sqlite3_bind_int64(statement, 1, afterRowID)
        sqlite3_bind_int(statement, 2, Int32(pageSize + 1))

        var messages: [RawMessage] = []
        var maxScannedRowID = afterRowID
        var scannedCount = 0
        var hasMore = false
        var lastStepCode: Int32 = SQLITE_DONE

        while true {
            lastStepCode = sqlite3_step(statement)
            guard lastStepCode == SQLITE_ROW else { break }

            scannedCount += 1
            if scannedCount > pageSize {
                hasMore = true
                break
            }

            let rowID = sqlite3_column_int64(statement, 0)
            if rowID > maxScannedRowID {
                maxScannedRowID = rowID
            }

            var bodyText = ""
            if let textPtr = sqlite3_column_text(statement, 1) {
                bodyText = String(cString: textPtr)
            }

            if bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let blobPtr = sqlite3_column_blob(statement, 2) {
                let blobSize = Int(sqlite3_column_bytes(statement, 2))
                if blobSize > 0 {
                    let blobData = Data(bytes: blobPtr, count: blobSize)
                    if let decoded = AttributedBodyDecoder.decode(blobData) {
                        bodyText = decoded
                    }
                }
            }

            let sender: String
            if let senderPtr = sqlite3_column_text(statement, 3) {
                sender = String(cString: senderPtr)
            } else {
                sender = ""
            }

            let rawDate = sqlite3_column_int64(statement, 4)
            let date = decodeAppleMessageDate(rawDate)

            if !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                messages.append(RawMessage(rowID: rowID, text: bodyText, sender: sender, date: date))
            }
        }

        if !hasMore && lastStepCode != SQLITE_DONE {
            throw MessagesDatabaseError.stepFailed(
                code: lastStepCode,
                message: String(cString: sqlite3_errmsg(db))
            )
        }

        return MessageFetchBatch(
            messages: messages,
            maxScannedRowID: maxScannedRowID,
            hasMore: hasMore
        )
    }

    private func openReadOnly() throws -> OpaquePointer {
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        let status = sqlite3_open_v2(databaseURL.path, &db, flags, nil)
        guard status == SQLITE_OK, let openedDB = db else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "Unknown error"
            if let db { sqlite3_close(db) }
            throw MessagesDatabaseError.openFailed(path: databaseURL.path, code: status, message: message)
        }
        // Avoid SQLITE_BUSY errors while Messages is flushing WAL pages.
        sqlite3_busy_timeout(openedDB, 1000)
        return openedDB
    }

    private func decodeAppleMessageDate(_ rawDate: Int64) -> Date {
        if rawDate <= 0 {
            return Date()
        }
        // Modern macOS stores nanoseconds since 2001-01-01; older databases used seconds.
        let secondsSinceAppleEpoch: TimeInterval
        if rawDate > 1_000_000_000_000 {
            secondsSinceAppleEpoch = TimeInterval(rawDate) / 1_000_000_000.0
        } else {
            secondsSinceAppleEpoch = TimeInterval(rawDate)
        }
        return Date(timeIntervalSince1970: secondsSinceAppleEpoch + Self.appleEpochOffset)
    }
}
