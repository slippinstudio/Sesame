import AppKit
import ApplicationServices
import Darwin
import Foundation

struct PermissionStatus: Equatable, Sendable {
    var fullDiskAccess: Bool
    var accessibility: Bool

    static let unknown = PermissionStatus(fullDiskAccess: false, accessibility: false)
}

enum PermissionManager {
    static func currentStatus(customMailDirectory: String? = nil) -> PermissionStatus {
        PermissionStatus(
            fullDiskAccess: hasFullDiskAccess(customMailDirectory: customMailDirectory),
            accessibility: hasAccessibilityAccess(prompt: false)
        )
    }

    static func hasFullDiskAccess(customMailDirectory: String? = nil) -> Bool {
        let reader = MessagesDatabaseReader()
        if FileManager.default.fileExists(atPath: reader.databaseURL.path) {
            return reader.canOpen()
        }

        if let custom = customMailDirectory?.trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty {
            let expanded = (custom as NSString).expandingTildeInPath
            if FileManager.default.fileExists(atPath: expanded) {
                return (try? FileManager.default.contentsOfDirectory(atPath: expanded)) != nil
            }
        }

        let mailDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mail", isDirectory: true)
        if FileManager.default.fileExists(atPath: mailDir.path) {
            return (try? FileManager.default.contentsOfDirectory(atPath: mailDir.path)) != nil
        }

        // Fallback for fresh Macs where neither Messages nor Mail has initialized local stores yet.
        let fd = open("/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY)
        if fd >= 0 {
            close(fd)
            return true
        }
        return false
    }

    static func hasAccessibilityAccess(prompt: Bool = false) -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func openFullDiskAccessSettings() {
        openSettingsURL("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
    }

    static func openAccessibilitySettings() {
        openSettingsURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    private static func openSettingsURL(_ rawURL: String) {
        guard let url = URL(string: rawURL) else { return }
        NSWorkspace.shared.open(url)
    }
}
