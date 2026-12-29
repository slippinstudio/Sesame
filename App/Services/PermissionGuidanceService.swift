import AppKit
import Combine
import Foundation
import GrantKit

enum PermissionGuidanceOwner {
    case onboarding
    case settings
}

@MainActor
final class PermissionGuidanceService {
    private let companion: CompanionPanelController
    private var activeOwner: PermissionGuidanceOwner?
    private var windowCloseObserver: AnyCancellable?
    private var settingsTerminationObserver: AnyCancellable?
    private var sessionStateObserver: AnyCancellable?

    init() {
        companion = CompanionPanelController()
    }

    func openFullDiskAccessGuide(owner: PermissionGuidanceOwner = .settings, onGranted: (@MainActor () -> Void)? = nil) {
        openGuide(for: .fullDiskAccess, owner: owner, onGranted: onGranted)
    }

    func openAccessibilityGuide(owner: PermissionGuidanceOwner = .settings, onGranted: (@MainActor () -> Void)? = nil) {
        openGuide(for: .accessibility, owner: owner, onGranted: onGranted)
    }

    func close(for owner: PermissionGuidanceOwner) {
        guard activeOwner == owner else { return }
        close()
    }

    func close() {
        clearSession()
        companion.dismiss()
    }

    private func clearSession() {
        activeOwner = nil
        windowCloseObserver = nil
        settingsTerminationObserver = nil
        sessionStateObserver = nil
    }

    private func openGuide(
        for permission: PermissionKind,
        owner: PermissionGuidanceOwner,
        onGranted: (@MainActor () -> Void)?
    ) {
        close()
        activeOwner = owner
        if let window = NSApp.keyWindow {
            windowCloseObserver = NotificationCenter.default.publisher(
                for: NSWindow.willCloseNotification, object: window
            )
            .sink { [weak self] _ in self?.close() }
        }
        settingsTerminationObserver = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didTerminateApplicationNotification)
            .receive(on: DispatchQueue.main)
            .compactMap { $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication }
            .filter { $0.bundleIdentifier == "com.apple.systempreferences" }
            .sink { [weak self] _ in self?.close(for: owner) }

        let locale = Bundle.main.preferredLocalizations.first.flatMap(GrantLocale.init(rawValue:)) ?? .en
        companion.startGuidance(for: permission, locale: locale) { [weak self] in
            self?.settingsTerminationObserver = nil
            self?.activeOwner = nil
            onGranted?()
        }
        sessionStateObserver = companion.objectWillChange
            // Read the updated state after objectWillChange fires.
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.companion.sessionState == .idle else { return }
                self.clearSession()
            }
    }
}
