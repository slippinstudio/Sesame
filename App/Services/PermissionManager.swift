import ApplicationServices
import Darwin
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
        // Folder-scoped grants can make Mail or Messages readable without full disk access.
        let fd = open("/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY)
        guard fd >= 0 else { return false }
        close(fd)
        return true
    }

    static func hasAccessibilityAccess(prompt: Bool = false) -> Bool {
        // Match GrantKit's all-applications check on macOS versions with per-app grants.
        if #available(macOS 27.3, *),
           let targetKey = loadAXConstant("kAXTrustedCheckOptionTargetBundleIdentifier") as String?,
           let allAppsTarget = loadAXConstant("kAXTrustedCheckTargetAllApplications") as String? {
            let options: [String: Any] = ["AXTrustedCheckOptionPrompt": prompt, targetKey: allAppsTarget]
            return AXIsProcessTrustedWithOptions(options as CFDictionary)
        }

        if prompt {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        return AXIsProcessTrusted()
    }

    private static func loadAXConstant(_ symbolName: String) -> CFString? {
        // Darwin's RTLD_DEFAULT searches the frameworks already loaded into the process.
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), symbolName) else {
            return nil
        }
        return symbol.assumingMemoryBound(to: CFString.self).pointee
    }
}
