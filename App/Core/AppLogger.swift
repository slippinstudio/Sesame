import Foundation
import OSLog

public final class AppLogger: Sendable {
    public static let shared = AppLogger()

    private static let maxLogFileSizeBytes: UInt64 = 2 * 1024 * 1024 // 2 MB

    public let logFileURL: URL
    private let osLogger = Logger(subsystem: "com.slippinstudio.Sesame", category: "App")
    private let queue = DispatchQueue(label: "com.slippinstudio.Sesame.logger", qos: .utility)

    public init(logFileURL: URL = AppLogger.defaultLogFileURL) {
        self.logFileURL = logFileURL
    }

    public static var defaultLogFileURL: URL {
        let libraryURL = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library", isDirectory: true)
        return libraryURL
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("Sesame", isDirectory: true)
            .appendingPathComponent("app.log", isDirectory: false)
    }

    public func info(_ message: String) {
        osLogger.info("\(message, privacy: .public)")
        appendLine(level: "INFO", message: message)
    }

    public func warning(_ message: String) {
        osLogger.warning("\(message, privacy: .public)")
        appendLine(level: "WARN", message: message)
    }

    public func error(_ message: String) {
        osLogger.error("\(message, privacy: .public)")
        appendLine(level: "ERROR", message: message)
    }

    private func appendLine(level: String, message: String) {
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let line = "[\(timestamp)] [\(level)] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }

        queue.async { [logFileURL] in
            let fm = FileManager.default
            let dir = logFileURL.deletingLastPathComponent()
            if !fm.fileExists(atPath: dir.path) {
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }

            if let attrs = try? fm.attributesOfItem(atPath: logFileURL.path),
               let size = attrs[.size] as? UInt64,
               size > Self.maxLogFileSizeBytes {
                let backupURL = dir.appendingPathComponent("app.previous.log")
                try? fm.removeItem(at: backupURL)
                try? fm.moveItem(at: logFileURL, to: backupURL)
            }

            if fm.fileExists(atPath: logFileURL.path),
               let handle = try? FileHandle(forWritingTo: logFileURL) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: logFileURL, options: .atomic)
            }
        }
    }
}
