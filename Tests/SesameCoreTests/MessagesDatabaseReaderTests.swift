import Foundation
import SQLite3
import Testing
@testable import SesameCore

@Suite("MessagesDatabaseReader")
struct MessagesDatabaseReaderTests {
    @Test("Reads new incoming messages and falls back to attributedBody")
    func readsMessagesAndAttributedBody() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sesame-test-\(UUID().uuidString).db")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        var db: OpaquePointer?
        #expect(sqlite3_open(tempURL.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }

        let schemaSQL = """
        CREATE TABLE handle (ROWID INTEGER PRIMARY KEY, id TEXT);
        CREATE TABLE message (ROWID INTEGER PRIMARY KEY, text TEXT, attributedBody BLOB, handle_id INTEGER, is_from_me INTEGER, date INTEGER);
        INSERT INTO handle (ROWID, id) VALUES (1, '10690001');
        INSERT INTO message (ROWID, text, attributedBody, handle_id, is_from_me, date) VALUES (1, '旧短信 验证码 111111', NULL, 1, 0, 700000000000000000);
        INSERT INTO message (ROWID, text, attributedBody, handle_id, is_from_me, date) VALUES (2, '我发出的 验证码 222222', NULL, 1, 1, 700000001000000000);
        INSERT INTO message (ROWID, text, attributedBody, handle_id, is_from_me, date) VALUES (3, '新短信 验证码 333444', NULL, 1, 0, 700000002000000000);
        """
        #expect(sqlite3_exec(db, schemaSQL, nil, nil, nil) == SQLITE_OK)

        let bodyText = "【系统】您的动态密码为 555666"
        let utf8 = [UInt8](bodyText.utf8)
        var blob = Data("NSString".utf8)
        blob.append(contentsOf: [0x01, 0x2B, UInt8(utf8.count)])
        blob.append(contentsOf: utf8)

        var insertStmt: OpaquePointer?
        let insertSQL = "INSERT INTO message (ROWID, text, attributedBody, handle_id, is_from_me, date) VALUES (4, NULL, ?, 1, 0, 700000003000000000);"
        #expect(sqlite3_prepare_v2(db, insertSQL, -1, &insertStmt, nil) == SQLITE_OK)
        blob.withUnsafeBytes { rawBuffer in
            let _ = sqlite3_bind_blob(insertStmt, 1, rawBuffer.baseAddress, Int32(rawBuffer.count), nil)
        }
        #expect(sqlite3_step(insertStmt) == SQLITE_DONE)
        sqlite3_finalize(insertStmt)

        let reader = MessagesDatabaseReader(databaseURL: tempURL)
        #expect(try reader.latestRowID() == 4)

        let batch = try reader.fetchMessages(afterRowID: 1)
        #expect(batch.messages.count == 2)
        #expect(batch.maxScannedRowID == 4)
        #expect(batch.hasMore == false)
        #expect(batch.messages[0].rowID == 3)
        #expect(VerificationCodeParser.extractCode(from: batch.messages[0].text) == "333444")
        #expect(batch.messages[1].rowID == 4)
        #expect(VerificationCodeParser.extractCode(from: batch.messages[1].text) == "555666")
    }

    @Test("Advances maxScannedRowID across empty rows and paginates properly")
    func advancesPastConsecutiveEmptyRows() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sesame-empty-rows-\(UUID().uuidString).db")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        var db: OpaquePointer?
        #expect(sqlite3_open(tempURL.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }

        var sql = """
        CREATE TABLE handle (ROWID INTEGER PRIMARY KEY, id TEXT);
        CREATE TABLE message (ROWID INTEGER PRIMARY KEY, text TEXT, attributedBody BLOB, handle_id INTEGER, is_from_me INTEGER, date INTEGER);
        INSERT INTO handle (ROWID, id) VALUES (1, '10690001');
        """
        for i in 1...25 {
            sql += "INSERT INTO message (ROWID, text, attributedBody, handle_id, is_from_me, date) VALUES (\(i), NULL, NULL, 1, 0, \(700000000000000000 + Int64(i)));\n"
        }
        sql += "INSERT INTO message (ROWID, text, attributedBody, handle_id, is_from_me, date) VALUES (26, '您的验证码：778899', NULL, 1, 0, 700000000000000026);"
        #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)

        let reader = MessagesDatabaseReader(databaseURL: tempURL)

        let first = try reader.fetchMessages(afterRowID: 0, limit: 20)
        #expect(first.messages.isEmpty)
        #expect(first.maxScannedRowID == 20)
        #expect(first.hasMore == true)

        let second = try reader.fetchMessages(afterRowID: first.maxScannedRowID, limit: 20)
        #expect(second.messages.count == 1)
        #expect(second.maxScannedRowID == 26)
        #expect(second.hasMore == false)
        #expect(VerificationCodeParser.extractCode(from: second.messages[0].text) == "778899")
    }
}
