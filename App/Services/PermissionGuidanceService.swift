import AppKit
import Combine
import Foundation
import PermissionFlow

@MainActor
final class PermissionGuidanceService {
    private let controller: PermissionFlowController
    private var observers: Set<AnyCancellable> = []
    private var monitorTask: Task<Void, Never>?

    private static let maxPollAttempts = 360 // 3 minutes at 500ms interval

    init() {
        let localeIdentifier = Bundle.main.preferredLocalizations.first ?? "en"
        self.controller = PermissionFlow.makeController(
            configuration: .init(
                requiredAppURLs: [Bundle.main.bundleURL],
                promptForAccessibilityTrust: false,
                localeIdentifier: localeIdentifier
            )
        )
    }

    func openFullDiskAccessGuide(onGranted: (@MainActor () -> Void)? = nil) {
        close()
        let localeIdentifier = Bundle.main.preferredLocalizations.first ?? "en"
        controller.setLocaleIdentifier(localeIdentifier)
        controller.authorize(pane: .fullDiskAccess)
        startMonitoring(
            checkGranted: { PermissionManager.hasFullDiskAccess() },
            onGranted: onGranted
        )
    }

    func openAccessibilityGuide(onGranted: (@MainActor () -> Void)? = nil) {
        close()
        let localeIdentifier = Bundle.main.preferredLocalizations.first ?? "en"
        controller.setLocaleIdentifier(localeIdentifier)
        controller.authorize(pane: .accessibility)
        startMonitoring(
            checkGranted: { PermissionManager.hasAccessibilityAccess(prompt: false) },
            onGranted: onGranted
        )
    }

    func close() {
        observers.removeAll()
        monitorTask?.cancel()
        monitorTask = nil
        controller.closePanel()
    }

    private func startMonitoring(
        checkGranted: @escaping @MainActor () -> Bool,
        onGranted: (@MainActor () -> Void)?
    ) {
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                if checkGranted() {
                    self.close()
                    onGranted?()
                }
            }
            .store(in: &observers)

        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)
            .compactMap { $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication }
            .sink { [weak self] app in
                if app.bundleIdentifier == "com.apple.systempreferences" {
                    self?.close()
                }
            }
            .store(in: &observers)

        monitorTask = Task { @MainActor [weak self] in
            for _ in 0..<Self.maxPollAttempts {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self, !Task.isCancelled else { return }
                if checkGranted() {
                    self.close()
                    onGranted?()
                    return
                }
            }
            self?.close()
        }
    }
}
