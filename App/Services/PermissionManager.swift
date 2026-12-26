import AppKit
import ApplicationServices
import Foundation

struct PermissionStatus: Equatable, Sendable {
    var fullDiskAccess: Bool
    var accessibility: Bool

    static let unknown = PermissionStatus(fullDiskAccess: false, accessibility: false)
}

enum PermissionManager {
    static func currentStatus() -> PermissionStatus {
        PermissionStatus(
            fullDiskAccess: hasFullDiskAccess(),
            accessibility: hasAccessibilityAccess(prompt: false)
        )
    }

    static func hasFullDiskAccess() -> Bool {
        let reader = MessagesDatabaseReader()
        if FileManager.default.fileExists(atPath: reader.databaseURL.path) {
            return reader.canOpen()
        }

        let mailDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mail", isDirectory: true)
        return (try? FileManager.default.contentsOfDirectory(atPath: mailDir.path)) != nil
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
